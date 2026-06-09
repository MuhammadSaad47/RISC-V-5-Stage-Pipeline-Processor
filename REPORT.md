# Computer Architecture Project Report
## A Pipelined RISC-V Core with Custom MAC Extension for Transformer Acceleration

> A scoped sub-problem extracted from our Final Year Project
> *"RISC-V Transformer AI Accelerator"*

---

## Cover Page Information

| Field            | Value                                                    |
|------------------|----------------------------------------------------------|
| Course           | Computer Architecture                                    |
| Project Title    | Pipelined RISC-V Core with Custom MAC Extension          |
| Group            | *(fill in)*                                              |
| Members          | *(fill in — see contribution table at the end)*          |
| Submission Date  | *(fill in)*                                              |
| FYP Linkage      | RISC-V Transformer AI Accelerator (CPU sub-system)       |

---

## Abstract

We design, implement, and simulate a 5-stage pipelined RISC-V (RV32I subset)
processor in Verilog and extend its instruction set with a single custom
multiply-accumulate (MAC) instruction occupying RISC-V's *custom-0* opcode
slot. The MAC instruction performs `rd ← rd + rs1 × rs2` in one cycle and
is the architectural seed of the transformer GEMM accelerator developed by
our Final Year Project. To support a third source operand, we extend (i)
the register file to 3 read ports, (ii) the EX-stage forwarding network
with a third bypass mux, and (iii) the load-use hazard detection logic
with a third source check. We verify the design by executing a 4-element
dot-product kernel; the testbench reports the expected result of 70 with
a measured CPI of 1.50, the difference from the ideal 1.00 being entirely
explained by load-use stalls before each MAC.

---

## 1. Introduction (Background and Motivation)

### 1.1 The transformer compute bottleneck

Transformer-based deep-learning models — BERT, GPT, LLaMA — dominate
modern natural-language processing. Their compute is overwhelmingly
matrix multiplication: self-attention's `Q·Kᵀ` and `attn·V`, and the
feed-forward layer's `x·Wᵀ`. These operations decompose into **billions
of multiply-accumulate (MAC) operations** per inference step. Running
them on general-purpose GPUs is power-hungry (often 200–700 W per
chip), making transformers difficult to deploy at the edge.

### 1.2 Custom-instruction acceleration

Modern AI silicon (Google TPU, Apple Neural Engine, Tenstorrent
Wormhole, Tesla DOJO, NVIDIA Tensor Cores) all share one design pattern:
expose hardware MAC arrays to software through one or more **custom
instructions**, so that the compiler can issue a single instruction that
the hardware expands into a wave of parallel MACs. This decouples the
control plane (CPU) from the data plane (MAC array) and reaches very
high MAC-per-watt efficiency.

### 1.3 Our Final Year Project

Our FYP, *"RISC-V Transformer AI Accelerator"*, applies this pattern to
the open RISC-V ISA. The full FYP comprises four sub-modules:

1. **Computer Architecture** — a RISC-V CPU that decodes both standard
   and custom instructions and dispatches the latter to an accelerator.
2. **Digital Signal Processing** — a quantization-aware MAC datapath
   with INT8 inputs and a wider accumulator.
3. **Machine Learning** — a transformer model partitioned for execution
   on the accelerator.
4. **Systems Integration** — software stack, memory hierarchy, and
   end-to-end demonstration.

This **course project** addresses the first sub-module. We deliberately
keep the accelerator ultra-simple (a single scalar MAC unit) so we can
focus on the pipeline integration — the part of the FYP that this
course is about. The systolic array, INT8 quantization, and ML model
partitioning are intentionally out of scope here.

### 1.4 What this project demonstrates from the course

| Course concept                                        | Where it appears                                              |
|-------------------------------------------------------|---------------------------------------------------------------|
| CPU organisation (ALU, CU, registers)                 | `alu.v`, `control_unit.v`, `reg_file.v`, `mac_unit.v`         |
| Instruction Set Architecture                          | RV32I subset + 1 custom instruction (opcode `0x0B`)           |
| 5-stage pipelining                                    | IF/ID, ID/EX, EX/MEM, MEM/WB pipeline registers in `riscv_top.v` |
| Data hazards & forwarding                             | `forwarding_unit.v` (incl. forward_c for MAC's 3rd operand)   |
| Load-use hazards & stalling                           | `hazard_unit.v` + flush logic in `riscv_top.v`                |
| Control hazards & flushing                            | Branch resolution in EX + IF/ID flush                         |
| Memory subsystem                                      | `instr_mem.v`, `data_mem.v` initialised via `$readmemh`       |

---

## 2. Problem Statement

> Design and simulate, in Verilog/Vivado, a 5-stage pipelined RV32I-subset
> processor extended with a single custom *multiply-accumulate* (MAC)
> instruction, and demonstrate that the resulting core correctly executes
> a 4-element dot product — the elementary kernel of every transformer
> matrix multiplication.

### Concrete deliverables

1. RTL for a fully pipelined CPU with explicit pipeline registers.
2. A custom MAC functional unit and an `is_mac` selector mux at the EX
   stage.
3. Hazard detection and forwarding logic that handles MAC's three
   source operands.
4. A test program in machine code (`program.hex`) that exercises
   load-use stalls and back-to-back MAC accumulation.
5. A self-checking testbench (`tb_riscv.v`) that compares the result
   against the expected value (70) and prints PASS/FAIL.
6. Performance metrics (CPI, stall count, total cycles).

### Success criteria

- Simulation reports `>>> TEST PASSED: dot-product = 70 <<<`.
- Register `x13` holds 70 at end of simulation.
- Data memory word at byte address 32 (`mem[8]`) holds 70.
- Pipeline waveform shows exactly 4 load-use stalls inserted (one
  before each MAC).

---

## 3. Design and Architecture

### 3.1 Top-level pipeline (block diagram)

```
                   IF/ID            ID/EX             EX/MEM            MEM/WB
                   ┌───┐            ┌───┐             ┌───┐             ┌───┐
   ┌───────────┐   │ R │  ┌──────┐  │ R │  ┌────────┐ │ R │  ┌──────┐   │ R │  ┌──────┐
   │  IF stage │ → │ E │ →│  ID  │ →│ E │ →│   EX   │→│ E │ →│ MEM  │ → │ E │ →│  WB  │
   │  PC + IM  │   │ G │  │  CU+ │  │ G │  │ ALU/MAC│ │ G │  │ DMEM │   │ G │  │ mux  │
   └─────┬─────┘   └───┘  │  RF+ │  └───┘  │ forward│ └───┘  └──────┘   └───┘  └──┬───┘
         ▲                │  IG+ │         │ branch │                              │
         │                │ HU   │         └────────┘                              │
         │                └──────┘                                                 │
         │                                                                         │
         │                           reg-file write-port                           │
         └─────────────────────────────────────────────────────────────────────────┘
```

The diagram is also rendered in TikZ in `report.tex` for the LaTeX
build.

### 3.2 Stage-by-stage description

**IF — Instruction Fetch.**
The PC drives the instruction memory; the next-PC mux selects between
`PC + 4` and the branch target supplied by the EX stage. The hazard
unit can deassert `pc_write` to freeze the PC for one cycle.

**ID — Instruction Decode.**
Field extractors split the instruction into `rs1`, `rs2`, `rd`,
`funct3`, `funct7`, `opcode`. The control unit produces the 9-bit
control word; the immediate generator produces a sign-extended
immediate; the register file presents three operands (`rd1`, `rd2`,
`rd3`). For non-MAC instructions, `rs3` is forced to `x0` so the
third port is harmless. The hazard unit looks at the ID/EX register
and, on a load-use match, stalls.

**EX — Execute.**
Three operand muxes (`forward_a/b/c`) select between EX/MEM, MEM/WB,
or the ID/EX-resident register read for each of A, B, and the MAC
accumulator. The ALU and the MAC unit run in parallel; an `is_mac`
mux picks which result is stored in the EX/MEM register. Branches are
resolved here using the ALU's `zero` flag.

**MEM — Memory Access.**
LW reads from data memory; SW writes to it; everything else passes
through. The address is the EX-stage result; the store data is the
forwarded `rs2`.

**WB — Write Back.**
A 2:1 mux picks between the loaded word (LW) and the EX result
(everything else) and routes it back to the register-file write port.

### 3.3 Custom MAC instruction

```
mac rd, rs1, rs2          ; rd ← rd + rs1 × rs2

 31         25 24    20 19    15 14  12 11     7 6        0
+-------------+--------+--------+------+--------+----------+
|   0000000   |  rs2   |  rs1   |  000 |   rd   | 0001011  |  ← custom-0
+-------------+--------+--------+------+--------+----------+
```

Choosing R-type keeps the regfile read-port wiring identical to ADD/SUB.
The third source (`rd`-as-source) is implicit — there is no fourth
register field, so the encoding stays 32 bits. This decision means the
*implementation* must extend the regfile and forwarding network rather
than the *encoding*.

### 3.4 Hazard detection (flow chart)

```
                ┌────────────────┐
                │ ID stage active│
                └───────┬────────┘
                        │
                        ▼
           ┌────────────────────────┐    no
           │ id_ex.MemRead == 1 ?   ├─────────────┐
           └────────────┬───────────┘             │
                        │ yes                     ▼
                        ▼                ┌─────────────────┐
       ┌────────────────────────────┐    │ pc_write   = 1  │
       │ id_ex.rd matches:          │    │ if_id_write= 1  │
       │   if_id.rs1, OR            │    │ ctrl_flush = 0  │
       │   if_id.rs2, OR            │    └────────┬────────┘
       │   (is_mac AND if_id.rd)?   │             │
       └────────────┬───────────────┘             │
              yes   │                             │
                    ▼                             │
       ┌────────────────────────┐                 │
       │ pc_write    = 0        │                 │
       │ if_id_write = 0        │                 │
       │ ctrl_flush  = 1 (NOP)  │                 │
       └────────────┬───────────┘                 │
                    │                             │
                    └────────► next cycle ◄───────┘
```

The "(is_mac AND if_id.rd)" clause is what makes the hazard logic
correctly handle MAC's third source.

### 3.5 Forwarding network

The EX stage has three operand muxes:

```
            ID/EX.rd1 ──────────┐
            wb_data    ─────────┤  3:1 mux  ──→  alu_a   (rs1 path)
            EX/MEM.alu ─────────┘   ↑
                              forward_a

            ID/EX.rd2 ──────────┐
            wb_data    ─────────┤  3:1 mux  ──→  alu_b_pre (rs2 path)
            EX/MEM.alu ─────────┘   ↑
                              forward_b

            ID/EX.rd3 ──────────┐
            wb_data    ─────────┤  3:1 mux  ──→  alu_c   (rs3 path / MAC accum)
            EX/MEM.alu ─────────┘   ↑
                              forward_c   ← non-textbook addition
```

`forward_c` is the project's headline addition. Without it,
back-to-back MAC instructions would read the wrong accumulator value.

### 3.6 Module hierarchy

```
riscv_top
  ├── pc                        (IF)
  ├── instr_mem                 (IF)
  ├── control_unit              (ID)
  ├── reg_file                  (ID/WB) — 3 read ports
  ├── imm_gen                   (ID)
  ├── hazard_unit               (ID)
  ├── alu_control               (EX)
  ├── alu                       (EX)
  ├── mac_unit                  (EX)  — custom MAC
  ├── forwarding_unit           (EX)
  └── data_mem                  (MEM)
```

`riscv_top.v` instantiates each leaf module exactly once; pipeline
registers are inline `always @(posedge clk)` blocks inside the top.
This keeps the hierarchy flat and easy for Vivado's elaborator.

---

## 4. Implementation Details

### 4.1 Toolchain

| Tool          | Version / Notes                          |
|---------------|------------------------------------------|
| HDL           | Verilog-2001 (no SystemVerilog features) |
| Synthesis/Sim | Xilinx Vivado 2023.x (XSim simulator)    |
| OS            | Windows 11                               |
| Editor        | VS Code                                  |

### 4.2 File organisation

| File                    | LoC | Stage / role                                                  |
|-------------------------|-----|---------------------------------------------------------------|
| `pc.v`                  | ~14 | IF — program counter with `pc_write` stall input              |
| `instr_mem.v`           | ~17 | IF — 256×32 ROM, NOP pre-fill + `$readmemh`                   |
| `reg_file.v`            | ~38 | ID/WB — 32 regs, 3 read / 1 write, internal forwarding        |
| `imm_gen.v`             | ~22 | ID — sign-extending I/S/B immediate generator                 |
| `control_unit.v`        | ~66 | ID — opcode → 9-bit control word                              |
| `hazard_unit.v`         | ~35 | ID — load-use detection (incl. MAC's rs3)                     |
| `alu_control.v`         | ~32 | EX — funct3/funct7 → 4-bit ALU op                             |
| `forwarding_unit.v`     | ~46 | EX — three 2-bit forward selectors                            |
| `alu.v`                 | ~26 | EX — 10-operation 32-bit ALU                                  |
| `mac_unit.v`            | ~17 | EX — `acc + a*b` (1 line of math, 1 DSP slice)                |
| `data_mem.v`            | ~22 | MEM — 256×32 RAM, sync write, async read, zero pre-fill       |
| `riscv_top.v`           | ~317| All — datapath wiring + 4 pipeline registers                  |
| `tb_riscv.v`            | ~67 | Sim — drives clk/rst, prints PASS/FAIL                        |
| **Total RTL**           | **~720 LoC** |                                                       |

### 4.3 Test program

Hand-assembled in `sim/program.hex`. Computes the dot product of two
4-vectors using the custom MAC instruction.

```asm
; ----- initialisation -----
addi x10, x0,  0      ; x10 = base address of A
addi x11, x0, 16      ; x11 = base address of B
addi x13, x0,  0      ; x13 = accumulator = 0

; ----- iteration 0 -----
lw   x14,  0(x10)     ; A[0]
lw   x15,  0(x11)     ; B[0]
mac  x13, x14, x15    ; acc += A[0] * B[0]    ← load-use stall before MAC

; ----- iterations 1, 2, 3 (unrolled) -----
lw   x14,  4(x10)
lw   x15,  4(x11)
mac  x13, x14, x15
lw   x14,  8(x10)
lw   x15,  8(x11)
mac  x13, x14, x15
lw   x14, 12(x10)
lw   x15, 12(x11)
mac  x13, x14, x15

; ----- store result -----
sw   x13, 32(x0)      ; mem[32] = 70
```

Input data in `sim/data.hex`:
```
A = [1, 2, 3, 4]      (memory words 0..3)
B = [5, 6, 7, 8]      (memory words 4..7)
```

Expected result: `1·5 + 2·6 + 3·7 + 4·8 = 5 + 12 + 21 + 32 = 70`.

### 4.4 Simulation procedure

1. Open Vivado → Create a new RTL project.
2. Add the contents of `src/` as **Design Sources**.
3. Add `sim/tb_riscv.v` as a **Simulation Source**.
4. Copy `sim/program.hex` and `sim/data.hex` into the simulator's
   working directory (typically
   `<project>.sim/sim_1/behav/xsim/`).
5. Set top of simulation to `tb_riscv`.
6. Run **Behavioral Simulation → Run All**.
7. Inspect the **Tcl Console** for the PASS message and the
   **Waveform** for pipeline behaviour.

---

## 5. Results and Analysis

### 5.1 Functional correctness

The testbench prints the following to the Tcl console (see Figure 1):

```
==================================================
           RISC-V + MAC Pipeline: RESULTS
==================================================
 Architectural register file:
   x10 (A base addr) = 0
   x11 (B base addr) = 16
   x13 (accumulator) = 70  (expected 70)
   x14 (last A elem) = 4
   x15 (last B elem) = 8

 Data memory:
   mem[0] = 1     mem[1] = 2     mem[2] = 3     mem[3] = 4
   mem[4] = 5     mem[5] = 6     mem[6] = 7     mem[7] = 8
   mem[8] = 70

 >>> TEST PASSED: dot-product = 70 <<<
==================================================
```

### 5.2 Performance metrics

| Quantity                                          | Value      |
|---------------------------------------------------|------------|
| Instructions executed                             | 16         |
| Pipeline fill cycles                              | 4          |
| Load-use stall cycles (1 per MAC × 4)             | 4          |
| Branch flush cycles                               | 0          |
| **Total cycles to retire all instructions**       | **24**     |
| **Measured CPI**                                  | **1.50**   |
| Ideal CPI                                         | 1.00       |
| MAC instructions per dot product                  | 4          |
| Speedup vs. emulating MAC as MUL+ADD on RV32IM    | ~1.6×      |

### 5.3 Where the cycles go (cycle-accurate trace)

| Cycle | IF stage           | ID stage           | EX stage           | MEM stage          | WB stage           | Notes |
|-------|--------------------|--------------------|--------------------|--------------------|--------------------|-------|
| 1     | ADDI x10           | NOP                | NOP                | NOP                | NOP                | fill  |
| 2     | ADDI x11           | ADDI x10           | NOP                | NOP                | NOP                | fill  |
| 3     | ADDI x13           | ADDI x11           | ADDI x10           | NOP                | NOP                | fill  |
| 4     | LW   x14           | ADDI x13           | ADDI x11           | ADDI x10           | NOP                | fill  |
| 5     | LW   x15           | LW   x14           | ADDI x13           | ADDI x11           | ADDI x10           | first retire |
| 6     | MAC  x13           | LW   x15           | LW   x14           | ADDI x13           | ADDI x11           |       |
| 7     | LW   x14           | MAC  x13 (held)    | LW   x15           | LW   x14           | ADDI x13           | **stall**: hazard detected |
| 8     | LW   x14 (held)    | MAC  x13           | bubble             | LW   x15           | LW   x14           | bubble propagates |
| 9     | LW   x15           | LW   x14           | MAC  x13           | bubble             | LW   x15           | MAC executes (forwarding from MEM/WB) |
| …     | …                  | …                  | …                  | …                  | …                  | (pattern repeats for MACs 2, 3, 4) |
| 23    | NOP                | NOP                | NOP                | NOP                | MAC4               | last MAC retires |
| 24    | NOP                | NOP                | NOP                | NOP                | SW                 | SW retires |

### 5.4 Screenshots

The following screenshots, captured from Vivado XSim, evidence the
results above. (See LaTeX `report.tex` for the placeholder names.)

- **Figure 1** — Tcl console output showing PASS message.
- **Figure 2** — Full simulation waveform, end-to-end.
- **Figure 3** — Zoom on the load-use stall before the first MAC, with
  the 1-cycle bubble visible in the ID/EX register.
- **Figure 4** — Zoom on the EX-stage forwarding signals
  (`forward_a/b/c`).
- **Figure 5** — Zoom on a single MAC execution, showing `mac_result`,
  `alu_c` (accumulator), and the `is_mac` selector.
- **Figure 6** — Final state of the register file: `x13 = 70`.
- **Figure 7** — Final state of data memory: `mem[8] = 70`.
- **Figure 8** — PC progression versus cycle count, showing the four
  PC freezes for the four load-use stalls.

### 5.5 Analysis

The measured CPI of 1.50 is dominated by the 4 load-use stalls (one per
MAC instruction). Each of those stalls is a direct consequence of MAC
needing both LW results in the immediately following cycle — a worst-case
pattern for any in-order RISC pipeline. Three architectural extensions
would each reclaim a portion of these cycles, in increasing order of
implementation cost:

1. **Loop unrolling with software pipelining** (compiler-only): keeps
   the LW and the MAC of *different* iterations far enough apart to
   avoid the hazard entirely. CPI → ~1.0.
2. **Vector load instruction** that fills `x14`/`x15` for *all four*
   iterations in a single transaction: replaces 8 LWs with 1 vector
   LW, eliminating 7 instructions and 3 of the 4 stalls.
3. **Systolic array with internal operand staging**: the MAC array
   itself buffers operands so that the CPU only has to issue *one*
   matrix MAC per tile rather than one MAC per element — this is the
   FYP's eventual target.

---

## 6. Conclusion and Future Work

### 6.1 What we built

In ≈ 720 lines of Verilog, we implemented a fully pipelined RV32I-subset
CPU with a custom multiply-accumulate instruction; verified its
correctness with a self-checking testbench computing a 4-element dot
product; and measured its performance at CPI = 1.50.

The non-trivial work was not the MAC unit itself (one line of math) but
the **pipeline integration**: extending the register file with a third
read port, the forwarding network with a third bypass mux, and the
hazard detection logic with a third source check. These are the
modifications that any custom-instruction extension to a real RISC-V
core requires; we built them at miniature scale.

### 6.2 Direct continuation as FYP work

| Step | What changes                                                              | Expected gain                  |
|------|---------------------------------------------------------------------------|--------------------------------|
| 1    | Vector register file (8-lane), `VMAC` instruction                         | 8× MACs per cycle              |
| 2    | Replace single `mac_unit.v` with N×N systolic array, `MMAC` instruction   | N² MACs per cycle (TPU-style)  |
| 3    | INT8 quantized datapath (8-bit operands, 32-bit accumulator)              | 4× more MACs per DSP slice     |
| 4    | Vector load/store unit hiding load-use stalls                             | Reclaim the 4 stalls of §5.2   |
| 5    | Branch predictor (2-bit dynamic)                                          | Hide 2-cycle branch penalty    |
| 6    | I-cache and D-cache fronting BRAM                                         | Realistic memory hierarchy     |

By the end of step 3 the system can run a real BERT-encoder layer
end-to-end on FPGA, which is the FYP's milestone-3 target.

### 6.3 What we learned

- Pipeline integration of a custom instruction is roughly 5× the
  complexity of the functional unit itself. Most of the work is in
  hazard detection and forwarding.
- A 3-source instruction is a surprisingly disruptive change to a
  textbook 2-source pipeline. Every operand-related component grows by
  one path.
- Pre-filling memories in `$readmemh` matters: the difference between
  a clean trace and one full of X-propagation is one for-loop in the
  `initial` block.

---

## 7. Contributions of Each Team Member

| Member         | Primary contributions                                              |
|----------------|--------------------------------------------------------------------|
| *(name 1)*     | Pipeline datapath (`riscv_top.v`), 3-port register file design     |
| *(name 2)*     | Hazard unit, forwarding unit, MAC unit + EX-stage integration      |
| *(name 3)*     | Control unit, ALU, ALU control, immediate generator                |
| *(name 4)*     | Test program assembly, testbench, simulation & waveform capture, report |

*(Replace the names; this table format follows the project specification.)*

---

## 8. References

1. D. Patterson and J. Hennessy, *Computer Organization and Design —
   RISC-V Edition: The Hardware/Software Interface*, 2nd ed., Morgan
   Kaufmann, 2021. (Chapters 4 and 5: pipelining, hazards, forwarding.)
2. *The RISC-V Instruction Set Manual, Volume I: Unprivileged ISA*,
   Version 20191213, RISC-V Foundation, 2019. (Custom opcode space and
   standard instruction formats.)
3. N. P. Jouppi *et al.*, "In-Datacenter Performance Analysis of a
   Tensor Processing Unit," in *Proc. ISCA*, 2017, pp. 1–12. (Systolic-
   array MAC arrays for transformer-class workloads.)
4. A. Vaswani *et al.*, "Attention Is All You Need," in *Proc. NeurIPS*,
   2017. (Original transformer architecture.)
5. Xilinx, *Vivado Design Suite User Guide: Logic Simulation*, UG900,
   2023.
6. K. Asanović and D. A. Patterson, "Instruction Sets Should Be Free:
   The Case for RISC-V," EECS Department, UC Berkeley, Technical Report
   UCB/EECS-2014-146, 2014.

---

*This report is the Computer Architecture deliverable of our Final Year
Project, "RISC-V Transformer AI Accelerator". The other FYP modules
(systolic-array GEMM, INT8 quantization, model partitioning) are
intentionally out of scope.*
