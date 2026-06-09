# 07 — The Memory System

We have two **separate** memories: one for instructions, one for data.
This is a **Harvard architecture** — instructions and data are in
distinct address spaces and accessed by distinct ports. Real
microprocessors usually use a Von Neumann (single address space) main
memory and split into Harvard caches close to the core; for a course
project, having two physical memories is simpler and faster to
simulate.

## Layout

```
   ┌─────────────────────┐         ┌─────────────────────┐
   │  Instruction Memory │         │     Data Memory     │
   │   256 × 32 bits     │         │   256 × 32 bits     │
   │   read-only         │         │   read + write      │
   │   loaded at         │         │   loaded at         │
   │   sim start         │         │   sim start         │
   │   from program.hex  │         │   from data.hex     │
   └─────────────────────┘         └─────────────────────┘
            ▲                              ▲   │
            │ addr (PC)                    │   │ write_data
            │ instr (32-bit)               │   │
                                           │   ▼
        accessed in IF stage           accessed in MEM stage
```

Each memory is `256 × 32 bits = 1 KB`. That's enough for a course
program; the FYP will replace these with caches and a real DRAM model.

## How `$readmemh` works

```verilog
initial begin
    for (i = 0; i < 256; i = i + 1) mem[i] = 32'h00000013;  // NOP fill
    $readmemh("program.hex", mem);
end
```

`$readmemh` is a Verilog system task that:

1. Opens the file at simulation start (the `initial` block runs once).
2. Reads ASCII hex words separated by whitespace.
3. Loads them into the array starting at index 0 (or at addresses
   given by `@hex` markers in the file — we don't use those).

The loop above runs **before** `$readmemh`, so any address not covered
by the hex file is filled with NOP (`addi x0, x0, 0` = `0x00000013`).
This matters because:

- Without the pre-fill, addresses past the program would contain `X`
  (unknown) on simulation start.
- The PC keeps incrementing past the end of the program (we don't have
  a halt instruction). It would fetch X, decode X, and propagate X
  through every pipeline register. The simulator would still run, but
  signals would be unknown.
- With the pre-fill, post-program fetches return NOP — clean and
  predictable.

`data_mem.v` does the same with `0x00000000` fill.

## Word addressing

Both memories are word-addressable internally (one row = one 32-bit
word). The CPU produces **byte addresses** (because RV32I addresses are
byte-granular and instructions are 4-byte aligned). We convert byte →
word inside the memory module:

```verilog
assign instr = mem[addr[9:2]];
```

- `addr[1:0]` are the byte-within-word bits — they should be 0 for
  aligned access. We don't check; we just discard them.
- `addr[9:2]` give an 8-bit word index → 256 entries.
- `addr[31:10]` are ignored; we only have 1 KB.

This means the program lives at byte addresses **0 .. 92** (24 instructions
× 4 bytes), and the data sits at byte addresses **0 .. 60** in the data
memory.

## Initial data layout (`sim/data.hex`)

```
addr  0  4  8 12 16 20 24 28 32 ...
val   1  2  3  4  5  6  7  8  0  ...
      └─── A ───┘└─── B ───┘└── result lands here
```

After the program runs, byte address 32 (word index 8) holds **70** —
the dot product `Σ A[i]·B[i]`.

## Read/write semantics

### Instruction memory (`instr_mem.v`)
- Combinational read: `assign instr = mem[addr[9:2]];`
- No clock — IF stage uses the result the same cycle as the address
  appears.
- Read-only: no write port. Synthesizable to a ROM in real hardware.

### Data memory (`data_mem.v`)
- **Write** is synchronous (posedge):

  ```verilog
  always @(posedge clk) begin
      if (mem_write) mem[addr[9:2]] <= write_data;
  end
  ```
  Stores commit at the end of the MEM cycle.
- **Read** is combinational, gated by `mem_read`:

  ```verilog
  assign read_data = mem_read ? mem[addr[9:2]] : 32'b0;
  ```
  When the instruction in MEM isn't a load, we drive zeros. This
  isn't strictly necessary — the downstream stages don't use the
  data — but it makes simulation traces easier to read.

## Why instruction reads are async, data writes are sync

| Access type | Timing | Reason |
|-------------|--------|--------|
| Instr read  | Combinational | The IF stage is one cycle. PC settles at posedge, instruction must be ready by the time the IF/ID register latches at the next posedge. A registered (1-cycle) instr memory would push fetch to two cycles. |
| Data write  | Synchronous (posedge) | Stores must commit at a deterministic moment so subsequent loads see them. Async writes would be unpredictable. |
| Data read   | Combinational | Same reason as instr reads — the MEM stage is one cycle long. The MEM/WB register at the next posedge captures the loaded value. |

Yes, this is **a 1-port memory with async read and sync write**, which
is exactly what FPGA block RAM provides natively. Vivado's BRAM
inference will pick this up automatically.

## Connection to the rest of the pipeline

| Stage | Memory access | Driven by                                  |
|-------|---------------|--------------------------------------------|
| IF    | Instr read    | `pc_out`                                   |
| MEM   | Data read     | `ex_mem_alu_r` (the ALU's address result), gated by `ex_mem_mem_read` |
| MEM   | Data write    | `ex_mem_alu_r` for address, `ex_mem_rd2_r` for data, gated by `ex_mem_mem_write` |

Note that `ex_mem_rd2_r` is the *forwarded* `rs2` from the EX stage,
because by the time we hit MEM, any producer ahead of us in the pipeline
might have updated the source register. We capture the right value at
EX-time and just carry it through.

## Hex-file gotcha when running in Vivado XSim

`$readmemh("program.hex", ...)` looks in the simulator's working
directory. Vivado's default working directory for XSim is:

```
<project>.sim/sim_1/behav/xsim/
```

Either:
- copy `program.hex` and `data.hex` into that directory each time you
  run, **or**
- change the call to use an absolute path: `$readmemh("C:/Users/zorai/Desktop/ca project/sim/program.hex", ...)`.

The README explains the first option (which keeps the RTL portable).
