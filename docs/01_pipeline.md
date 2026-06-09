# 01 — The 5-Stage Pipeline

A **non-pipelined** CPU executes one instruction at a time: it fetches it,
decodes it, executes it, accesses memory, writes back, and only **then**
fetches the next one. If each step takes 2 ns, one instruction takes 10 ns
and the CPU runs at 100 MIPS at best.

A **pipelined** CPU keeps all five resources busy at once, like an
assembly line. In the steady state, **one new instruction retires every
clock cycle** even though each instruction still individually takes 5
cycles to flow through. Throughput goes up by ~5× without any logic
becoming faster.

## The five stages

| # | Name | What happens | Files involved |
|---|------|--------------|----------------|
| 1 | **IF** — Instruction Fetch | Use PC to read an instruction from instruction memory; PC + 4 → next PC | `pc.v`, `instr_mem.v`, top-level IF block |
| 2 | **ID** — Instruction Decode | Split the 32-bit instruction into opcode/rs1/rs2/rd/funct3/funct7; read register file; sign-extend immediate; produce control signals; check for hazards | `control_unit.v`, `reg_file.v`, `imm_gen.v`, `hazard_unit.v` |
| 3 | **EX** — Execute | Run the ALU (or the MAC unit) on operands selected by the forwarding muxes; resolve branches; compute memory addresses for LW/SW | `alu.v`, `alu_control.v`, `mac_unit.v`, `forwarding_unit.v` |
| 4 | **MEM** — Memory access | LW: read data memory; SW: write data memory; everything else: pass through | `data_mem.v` |
| 5 | **WB** — Write Back | Pick between memory data and ALU/MAC result; write to the destination register | top-level WB block, `reg_file.v` |

## Pipeline registers (the latches between stages)

The trick that makes pipelining work is that **each stage operates on the
output of the previous cycle's previous stage**. So between every pair of
stages there is a register — it captures everything the next stage will
need. We have four:

| Register | Holds (highlights)                                                         |
|----------|----------------------------------------------------------------------------|
| **IF/ID** | `pc`, `instr` |
| **ID/EX** | `pc`, `rd1`, `rd2`, `rd3`, `imm`, `rs1`, `rs2`, `rs3`, `rd`, `funct3`, `funct7`, all 9 control bits |
| **EX/MEM** | EX result (ALU or MAC), store-data, `rd`, MEM/WB control bits |
| **MEM/WB** | EX result, loaded-from-memory data, `rd`, WB control bits |

In `riscv_top.v` the registers are written by four `always @(posedge clk)`
blocks. There is no separate "stage" module — the stages are *defined*
by which signals are upstream and which are downstream of each register.

## Dataflow diagram

```
       PC                 IF/ID                ID/EX                EX/MEM                MEM/WB
        │                   │                    │                     │                     │
   ┌────▼────┐         ┌────▼────┐          ┌────▼────┐           ┌────▼────┐           ┌────▼────┐
   │  PC+4   │   ───▶  │ control │  ──────▶ │  ALU /  │  ───────▶ │  data   │  ───────▶ │   WB    │
   │ instMem │         │ regFile │          │   MAC   │           │  mem    │           │   mux   │
   └─────────┘         │ imm gen │          │ branch  │           └─────────┘           └────┬────┘
                       │ hazard  │          │ forward │                                      │
                       └─────────┘          └─────────┘                                      │
                            ▲                                                                │
                            └────────────────────  reg-file write port  ◀────────────────────┘
```

## How the stages stay in lock-step

Every stage runs every cycle. The pipeline registers update on the
positive clock edge:

- IF stage produces an instruction. **At posedge**, IF/ID latches it.
- ID stage *that next cycle* sees the new IF/ID contents and produces
  control signals + register reads.
- **At posedge**, ID/EX latches the ID outputs.
- … and so on for EX→MEM and MEM→WB.

If nothing went wrong, after 4 cycles of pipeline fill the CPU is
processing 5 instructions simultaneously, retiring one per cycle.

## When the lock-step is broken

There are exactly three reasons a stage might not advance normally:

1. **Load-use hazard** — an LW in EX has data the ID instruction needs.
   The hazard unit freezes the IF and ID stages for one cycle, and inserts
   a "bubble" (NOP) into ID/EX. See [`03_hazards_and_stalls.md`](03_hazards_and_stalls.md).
2. **Taken branch** — branch resolved in EX makes the two
   speculatively-fetched instructions in IF and ID wrong. They are
   replaced with NOPs in the same cycle they would have advanced.
   See [`03_hazards_and_stalls.md`](03_hazards_and_stalls.md).
3. **Reset** — every pipeline register clears to 0 / NOP.

In all three cases the *upstream* of the stall is held; the *downstream*
keeps advancing. That's why the bubble propagates forward and not
backward.

## Mapping back to the RTL

Look at `riscv_top.v`:

- Lines around the `IF stage` comment → stage 1 + IF/ID register.
- Lines around the `ID stage` comment → stage 2 + ID/EX register.
- Lines around the `EX stage` comment → stage 3 + EX/MEM register.
- Lines around the `MEM stage` comment → stage 4 + MEM/WB register.
- Lines around the `WB stage` comment → stage 5 (just a 2:1 mux).

Each pipeline register is a single `always @(posedge clk or posedge rst)`
block that latches a list of signals. Reading those blocks tells you
exactly what each stage produces.
