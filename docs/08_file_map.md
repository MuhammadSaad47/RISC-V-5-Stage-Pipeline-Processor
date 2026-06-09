# 08 — File-by-File Map

A quick reference for which file does what, and how files are
connected. Use this when navigating the source tree, or when answering
"where is X implemented?" in the viva.

## Tree

```
ca project/
├── src/                            ← all RTL
│   ├── pc.v
│   ├── instr_mem.v
│   ├── reg_file.v
│   ├── alu.v
│   ├── alu_control.v
│   ├── control_unit.v
│   ├── imm_gen.v
│   ├── mac_unit.v
│   ├── hazard_unit.v
│   ├── forwarding_unit.v
│   ├── data_mem.v
│   └── riscv_top.v                 ← top: instantiates everything above
├── sim/
│   ├── tb_riscv.v                  ← testbench
│   ├── program.hex                 ← machine-code program (24 lines)
│   └── data.hex                    ← input vectors A, B (16 lines)
├── docs/                           ← this folder
│   ├── 00_OVERVIEW.md
│   ├── 01_pipeline.md
│   ├── 02_isa_and_encoding.md
│   ├── 03_hazards_and_stalls.md
│   ├── 04_forwarding.md
│   ├── 05_register_file_design.md
│   ├── 06_mac_extension.md
│   ├── 07_memory_system.md
│   └── 08_file_map.md (this file)
├── README.md                       ← Vivado run steps
└── REPORT.md                       ← course report
```

## File-by-file

### `src/pc.v`
The program counter. A 32-bit register that holds the address of the
instruction currently being fetched. Updates on every clock edge unless
`pc_write = 0` (load-use stall). Resets to `0`. ~14 lines of RTL.
- **Stage**: IF
- **Reads**: `pc_in` (the next-PC mux output in `riscv_top`).
- **Writes**: `pc_out` (drives `instr_mem.addr`).
- **Read more**: [`01_pipeline.md`](01_pipeline.md), [`03_hazards_and_stalls.md`](03_hazards_and_stalls.md).

### `src/instr_mem.v`
Read-only memory holding the program. 256 × 32 bits, loaded from
`sim/program.hex` at simulation start. Pre-filled with NOP so post-program
fetches don't propagate X.
- **Stage**: IF
- **Read more**: [`07_memory_system.md`](07_memory_system.md).

### `src/reg_file.v`
The 32-entry × 32-bit register file. **Three** read ports (rs1, rs2,
rs3) and one write port. Has internal write-then-read forwarding so
that an in-progress WB is visible to a same-cycle ID read.
- **Stage**: ID (read), WB (write)
- **Read more**: [`05_register_file_design.md`](05_register_file_design.md).

### `src/imm_gen.v`
Sign-extends and reorders immediate fields out of the instruction word
for I-type, S-type, and B-type instructions. R-type and the custom MAC
have no immediate, so the output is 0.
- **Stage**: ID
- **Read more**: [`02_isa_and_encoding.md`](02_isa_and_encoding.md).

### `src/control_unit.v`
Decodes the 7-bit opcode into 9 control bits (`branch`, `mem_read`,
`mem_to_reg`, `alu_op`, `mem_write`, `alu_src`, `reg_write`, `is_mac`,
plus the 2-bit `alu_op`). Sets `is_mac` for opcode `0x0B` — that single
bit ripples through the rest of the pipeline.
- **Stage**: ID
- **Read more**: [`02_isa_and_encoding.md`](02_isa_and_encoding.md), [`06_mac_extension.md`](06_mac_extension.md).

### `src/hazard_unit.v`
Detects load-use hazards. If a LW is in EX and its destination matches
any source of the instruction in ID (including MAC's third source `rd`),
asserts `pc_write=0`, `if_id_write=0`, `ctrl_flush=1` to insert a
1-cycle bubble.
- **Stage**: ID
- **Read more**: [`03_hazards_and_stalls.md`](03_hazards_and_stalls.md).

### `src/alu.v`
A 32-bit ALU with 10 operations (ADD, SUB, AND, OR, XOR, SLL, SRL, SRA,
SLT, SLTU). Drives a `zero` flag for branch comparison.
- **Stage**: EX

### `src/alu_control.v`
Translates the 2-bit `alu_op` (from `control_unit`) plus
`funct3`/`funct7` from the instruction into the 4-bit operation code
fed to `alu.v`.
- **Stage**: EX

### `src/mac_unit.v`
The custom multiply-accumulate functional unit. Combinational:
`result = acc + a*b`. Lives in EX, in parallel with the ALU; an
`is_mac` mux picks its output for the EX/MEM register.
- **Stage**: EX
- **Read more**: [`06_mac_extension.md`](06_mac_extension.md).

### `src/forwarding_unit.v`
Generates three 2-bit forward signals (`forward_a`, `forward_b`,
`forward_c`) that select among the EX/MEM, MEM/WB, and ID/EX paths for
each of the three EX-stage operand muxes. The third mux is for the MAC
accumulator.
- **Stage**: EX
- **Read more**: [`04_forwarding.md`](04_forwarding.md).

### `src/data_mem.v`
Read-write data memory. 256 × 32 bits, loaded from `sim/data.hex` at
simulation start, pre-filled with zeros. Combinational read (gated by
`mem_read`) and synchronous write (gated by `mem_write`).
- **Stage**: MEM
- **Read more**: [`07_memory_system.md`](07_memory_system.md).

### `src/riscv_top.v`
The top-level module. Instantiates all 11 sub-modules above and wires
them through the 4 pipeline registers (IF/ID, ID/EX, EX/MEM, MEM/WB).
Also contains the next-PC mux, the EX-stage forwarding muxes, the
branch-target adder, and the WB-stage `mem_to_reg` mux. ~310 lines.
- **Stage**: All
- **Read more**: [`01_pipeline.md`](01_pipeline.md).

### `sim/tb_riscv.v`
The self-checking testbench. Drives `clk` and `rst`, lets the program
run for 200 cycles, then prints the final register-file and data-memory
state and asserts the dot product equals 70.
- **Read more**: `README.md`.

### `sim/program.hex`
24 lines of hex. The first 16 are the dot-product program (4 ADDIs,
8 LWs, 4 MACs, 1 SW); the rest are NOPs (technically not needed
because we pre-fill with NOPs in `instr_mem.v`, but kept for
documentation).

### `sim/data.hex`
16 lines of hex. First 8 hold the input vectors A=[1..4] and B=[5..8].
The 9th word (byte address 32) is where the SW will store the result.
The rest are zeros.

## Module dependency graph

```
                        ┌──────────────┐
                        │  riscv_top   │
                        └──────┬───────┘
                               │ instantiates
   ┌────────┬────────┬────────┬─┴──────┬────────┬────────┬────────┐
   ▼        ▼        ▼        ▼        ▼        ▼        ▼        ▼
  pc    instr_mem reg_file imm_gen control hazard  alu_control alu
                                    _unit  _unit                  │
                                                                  ▼
                                                             ┌────────┐
                                                             │mac_unit│
                                                             └────────┘
                                                       ┌────────────┐
                                                       │forward_unit│
                                                       └────────────┘
                                                          ┌────────┐
                                                          │data_mem│
                                                          └────────┘
```

`riscv_top.v` instantiates each leaf module exactly once. Leaf modules
do not instantiate each other. This keeps the design hierarchy flat and
easy to navigate (and easy for Vivado's elaborator to schedule).

## Where to look when …

| You want to know                                  | Look at                              |
|---------------------------------------------------|--------------------------------------|
| What instructions are supported                   | `control_unit.v`                     |
| How MAC is encoded                                | `02_isa_and_encoding.md` + `program.hex` |
| Where the MAC operation actually happens          | `mac_unit.v` + EX section of `riscv_top.v` |
| How a stall is generated                          | `hazard_unit.v` + IF/ID block of `riscv_top.v` |
| Where the forwarding muxes live                   | `forwarding_unit.v` (selects), `riscv_top.v` (the muxes themselves) |
| What's in each pipeline register                  | The four `always @(posedge clk)` blocks in `riscv_top.v` |
| How the test program is built                     | `program.hex` and `02_isa_and_encoding.md` |
| Where the result is stored                        | `data_mem.v` mem[8] (after SW), checked by `tb_riscv.v` |
