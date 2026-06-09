# RISC-V Pipeline + Custom MAC Extension — Computer Architecture Project

This project is the **Computer Architecture course slice** of our Final Year
Project, *"RISC-V Transformer AI Accelerator"*. We implement a 5-stage
pipelined RV32I subset core in Verilog and extend the ISA with a custom
**MAC (multiply-accumulate)** instruction — the seed of the systolic-array
GEMM engine that the FYP will eventually attach to the core.

## Course concepts demonstrated
- CPU organisation: ALU, Control Unit, Register File, custom MAC functional unit
- Instruction Set Architecture: RV32I subset + 1 custom instruction (opcode `0x0B`)
- Pipelining: 5 stages (IF / ID / EX / MEM / WB) with pipeline registers
- Data hazards: EX-stage **forwarding** (rs1, rs2, and a new rs3 path for MAC)
- Load-use hazards: detection unit + 1-cycle stall (bubble in ID/EX)
- Control hazards: branch resolved in EX, 2 fetched instructions flushed
- Memory: word-addressable instruction & data memories initialised from hex

## Repository layout
```
ca project/
├── src/
│   ├── pc.v
│   ├── reg_file.v          (3-read-port; rs3 used by MAC)
│   ├── alu.v
│   ├── alu_control.v
│   ├── control_unit.v
│   ├── imm_gen.v
│   ├── mac_unit.v          (rd <= rd + rs1 * rs2)
│   ├── hazard_unit.v
│   ├── forwarding_unit.v
│   ├── instr_mem.v
│   ├── data_mem.v
│   └── riscv_top.v         (top-level datapath + pipeline registers)
├── sim/
│   ├── tb_riscv.v          (self-checking testbench)
│   ├── program.hex         (4-element dot-product test program)
│   └── data.hex            (input vectors A=[1..4], B=[5..8])
├── docs/                   (concept-by-concept documentation)
│   ├── 00_OVERVIEW.md      (start here)
│   ├── 01_pipeline.md      (the 5 stages)
│   ├── 02_isa_and_encoding.md (instructions + custom MAC encoding)
│   ├── 03_hazards_and_stalls.md (data, load-use, control hazards)
│   ├── 04_forwarding.md    (the 3 forwarding paths, incl. forward_c)
│   ├── 05_register_file_design.md (3 read ports + internal forwarding)
│   ├── 06_mac_extension.md (MAC unit + link to FYP roadmap)
│   ├── 07_memory_system.md (instr / data memories, $readmemh)
│   └── 08_file_map.md      (file-by-file reference)
├── REPORT.md               (project report — open for PDF/DOCX export)
└── README.md
```

## Where to read which concept
For studying or viva prep, the `docs/` folder explains every concept
in detail with cross-links between files. Start with
[`docs/00_OVERVIEW.md`](docs/00_OVERVIEW.md).

## Custom MAC instruction
| field    | value           |
|----------|-----------------|
| opcode   | `0001011` (0x0B, RISC-V *custom-0*) |
| funct3   | `000`           |
| funct7   | `0000000`       |
| format   | R-type          |
| semantics| `rd <= rd + rs1 * rs2` |

Because `rd` is also a **source operand**, the register file gains a 3rd
read port and the forwarding unit gains a 3rd mux.

## Test program (in `sim/program.hex`)
Computes the dot product of two 4-vectors:
```
A = [1, 2, 3, 4]
B = [5, 6, 7, 8]
result = 1*5 + 2*6 + 3*7 + 4*8 = 70
```
Stored back to data memory word index 8 (byte address 32).

## How to run in Vivado (GUI)
1. **Create project** → RTL Project → *do not* specify a target board.
2. **Add Sources → Add Files** → select all 11 files in `src/` (set as
   *Design Sources*).
3. **Add Sources → Add Simulation Sources** → select `sim/tb_riscv.v`
   (set as *Simulation Sources*).
4. In *Project Settings → Simulation → Compilation*, set the simulator's
   working directory (or copy `sim/program.hex` and `sim/data.hex` into the
   simulation `xsim` working folder so `$readmemh` finds them — typically
   `<proj>/<proj>.sim/sim_1/behav/xsim/`).
5. Set top-level simulation module to `tb_riscv`.
6. **Run Simulation → Run Behavioral Simulation**.
7. Drive the simulation forward (Run All) and observe the Tcl/console
   output and the waveform.

### Quick alternative — Vivado batch
From the project root:
```
xvlog src/*.v sim/tb_riscv.v
xelab -debug typical tb_riscv -s tb_sim
xsim tb_sim -R
```
(Run from the `sim/` directory so `program.hex` and `data.hex` are found,
or pass `-d` paths.)

## Expected console output
```
==================================================
           RISC-V + MAC Pipeline: RESULTS
==================================================
 Cycle time: 10 ns (100 MHz simulated)

 Architectural register file:
   x10 (A base addr) = 0
   x11 (B base addr) = 16
   x13 (accumulator) = 70  (expected 70)
   x14 (last A elem) = 4
   x15 (last B elem) = 8

 Data memory:
   mem[0] (byte addr 0)  = 1
   mem[1] (byte addr 4)  = 2
   mem[2] (byte addr 8)  = 3
   mem[3] (byte addr 12) = 4
   mem[4] (byte addr 16) = 5
   mem[5] (byte addr 20) = 6
   mem[6] (byte addr 24) = 7
   mem[7] (byte addr 28) = 8
   mem[8] (byte addr 32) = 70

 >>> TEST PASSED: dot-product = 70 <<<
==================================================
```

## Performance numbers (analytical)
- 16 instructions in the test program.
- Each `MAC` follows a `LW` that produces one of its operands → 1 stall per MAC.
- 4 MACs ⇒ 4 stalls.
- Cycles ≈ 4 (fill) + 16 (issue) + 4 (stalls) = 24 cycles.
- Ideal CPI = 1.0; observed CPI = 24/16 ≈ 1.50 (dominated by load-use stalls,
  which the FYP's wider memory front-end will hide).

## Submission package
`GroupName_ArchProject.zip` should contain:
- `src/` (all 11 Verilog files)
- `sim/` (`tb_riscv.v`, `program.hex`, `data.hex`)
- `README.md`
- `REPORT.pdf` (export `REPORT.md`)
- Simulation logs / waveform screenshots produced by Vivado.
