# 05 — The Register File (with two non-textbook tweaks)

The register file is the single most-touched component in a CPU: every
instruction reads it and most write to it. RV32I says it has 32
registers, each 32 bits wide. `x0` is hardwired to zero — writes to it
are silently ignored, reads always return 0.

A vanilla MIPS/RISC-V regfile has **two** read ports (`rs1`, `rs2`) and
**one** write port (`rd`). Ours has two project-specific tweaks:

1. **Three** read ports (the third for MAC's accumulator).
2. **Internal write-then-read forwarding** (a tiny mux on each read
   port).

Both are explained below.

---

## Tweak 1 — A third read port

### Why

A standard ALU instruction reads two source registers. Our MAC reads
three: `rs1`, `rs2`, **and** `rd` (the previous accumulator value).
There are two ways to provide the third value:

| Option | Pros | Cons |
|--------|------|------|
| Add a 3rd read port | Simple, same cycle, same forwarding patterns work | Costs hardware area |
| Multi-cycle MAC: read `rd` in cycle 1, do MAC in cycle 2 | Cheaper | Breaks the 1-IPC pipeline; new structural hazard with concurrent reads |

We chose the 3rd port. On an FPGA, register files are usually built
from distributed RAM or LUTs, and adding one more read port duplicates
the storage but keeps the timing single-cycle. For a 32-entry × 32-bit
file that's a non-issue at this scale.

### How

```verilog
module reg_file(
    ...
    input  [4:0]  rs1, rs2, rs3, rd,
    ...
    output [31:0] rd1, rd2, rd3,
    ...
);
    reg [31:0] regs [0:31];
    ...
    assign rd1 = ... regs[rs1];
    assign rd2 = ... regs[rs2];
    assign rd3 = ... regs[rs3];   // ← the third port
endmodule
```

In `riscv_top.v`, the third address is wired to `rd` of the IF/ID
instruction **only when it is a MAC**:

```verilog
wire [4:0] rs3 = is_mac_c ? rd : 5'b0;
```

For non-MAC instructions, `rs3` is forced to `x0`, so `rd3 = 0` and the
third port is harmless.

### Knock-on effect on the rest of the pipeline

Because `rs3` is a real source register, the **forwarding unit** has to
compare it against `ex_mem_rd` and `mem_wb_rd`, just like `rs1`/`rs2`.
That's what `forward_c` is for. Similarly the **hazard detection** has
to check `rs3 == id_ex.rd` for load-use. Both extensions are documented
in [`03_hazards_and_stalls.md`](03_hazards_and_stalls.md) and
[`04_forwarding.md`](04_forwarding.md).

---

## Tweak 2 — Internal write-then-read forwarding

### The problem

Imagine this exact alignment:

```
cycle:           N
   regfile WRITE port:  rd=14, write_data=99   (an LW completing)
   regfile READ  port:  rs1=14                 (next instr reading x14)
```

The read happens combinationally, **before** the posedge that completes
the write. So the read returns the **old** value, not 99. The
instruction in ID would carry on with a stale operand.

### Why no other forwarding mux saves us

Look back at [`04_forwarding.md`](04_forwarding.md). The EX-stage
forwarding muxes catch producers in EX/MEM (1 ahead) and MEM/WB
(2 ahead). The case here is the producer being in MEM/WB **at the same
cycle** as a stalled consumer is in ID. By the time the consumer
reaches EX, the producer has *already left* MEM/WB — the regfile is the
only place the value lives. So this read **must** see the just-written
value.

### The fix

A small mux on each read port:

```verilog
assign rd1 = (rs1 == 0) ? 0 :
             (reg_write && rd == rs1) ? write_data : regs[rs1];
```

Read this in English:

- "If you're asking for x0, the answer is 0."
- "Otherwise, if a write is happening **this same cycle** to the same
  register I'm reading, return the write data directly."
- "Otherwise return the storage cell."

Three lines of code, but they are the difference between a working
pipeline and a subtly wrong one. This is sometimes called **bypass
inside the regfile** or **rising-edge / falling-edge regfile**
(equivalent designs that achieve the same write-then-read semantics).

### Why we did it this way (combinational mux) vs. negedge writes

Two equivalent solutions exist:

1. Combinational write-then-read mux (what we did).
2. Write on the **falling** edge of the clock, so the read in the second
   half of the cycle naturally sees the new value.

Option 1 is purely synchronous (single clock edge), which is friendlier
to FPGA timing tools and to formal verification. Option 2 was used in
the original MIPS R2000 but is harder to retarget across technologies.
That's why most modern course CPUs use option 1, and so do we.

---

## What about `x0`?

`x0` (register zero) must always read as 0 and ignore writes. Both rules
are enforced:

- **Reads**: the leading `(rsN == 0) ? 0 : …` clause makes x0 always
  read as 0, even if some buggy instruction tried to "use" it.
- **Writes**: the always-block guard `if (reg_write && rd != 0)` means
  writes to x0 are silently dropped. This is also why our control unit
  is allowed to leave `reg_write = 1` for instructions whose result we
  don't care about — if the assembler chose `rd = x0`, the write is
  free to happen.

---

## Reset behavior

On reset, every register is cleared to 0:

```verilog
always @(posedge clk or posedge rst) begin
    if (rst) begin
        for (i = 0; i < 32; i = i + 1) regs[i] <= 32'b0;
    end else if (reg_write && rd != 5'b0) begin
        regs[rd] <= write_data;
    end
end
```

This guarantees a deterministic starting state for simulation and
synthesis.

---

## Summary

| Standard MIPS regfile | Our regfile |
|-----------------------|-------------|
| 2 read + 1 write port | **3** read + 1 write port |
| Posedge write, async read | Posedge write, async read **+ internal write-then-read forwarding mux** |
| Hard-wired x0 | Hard-wired x0 (same) |

The first tweak is a direct consequence of MAC's three-source semantics.
The second tweak is a generic pipeline correctness fix that happens to
matter *more* in our design because the load-use stall pushes more reads
into the same-cycle-as-write alignment than a textbook program does.

Look at `src/reg_file.v` lines 23–37 to see both tweaks live in the
RTL.
