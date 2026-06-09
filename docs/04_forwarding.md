# 04 — Forwarding (a.k.a. Bypassing)

Forwarding is the **single most important pipeline optimization**. It
turns most data hazards into a no-op. Without it, every dependent
instruction would need to stall — CPI would be miserable.

## The core idea

When a producer instruction is in EX/MEM or MEM/WB, **its result
already exists** as a 32-bit value sitting in a pipeline register. A
dependent instruction in EX would read a stale value from the register
file (because the producer hasn't reached WB yet). Instead of waiting,
we run a wire from the producer's pipeline register **straight back into
the EX stage's operand multiplexers**.

```
                              EX/MEM.alu_result
                               │
                               │   MEM/WB.write_back_data
                               │   │
                               │   │   ID/EX.rd1 (from regfile read)
                               ▼   ▼   ▼
                              ┌──────────┐
                       rs1 →  │   3:1    │ → ALU operand a
                              │   mux    │
                              └──────────┘
                               (forward_a)
```

If the value is already in the EX/MEM register: pick `forward = 10`.
If it's only as far as MEM/WB: pick `forward = 01`. Otherwise use the
register-file read.

## Encoding of the forward signals

```
forward_x  meaning              source
─────────  ───────────────────  ──────────────────────────────────────
   00      no forwarding         id_ex.rdN  (came from regfile read)
   01      forward from MEM/WB   wb_data    (the WB-stage mux output)
   10      forward from EX/MEM   ex_mem_alu (the previous EX result)
```

The MEM/WB priority (10 over 01) matters: if the same register was
written by *both* the EX/MEM-stage instruction *and* the MEM/WB-stage
instruction, the **more recent one** is in EX/MEM, so it wins. The code
in `forwarding_unit.v` checks EX/MEM first for exactly this reason.

## Why our pipeline has THREE forwarding muxes

A textbook MIPS pipeline only forwards `rs1` and `rs2`. We add a third,
**`forward_c`**, for the MAC accumulator (the `rd`-as-source path).

```verilog
// rs1 path
alu_a     = (forward_a==10) ? ex_mem_alu :
            (forward_a==01) ? wb_data    : id_ex_rd1;

// rs2 path
alu_b_pre = (forward_b==10) ? ex_mem_alu :
            (forward_b==01) ? wb_data    : id_ex_rd2;

// rs3 path (NEW — for MAC)
alu_c     = (forward_c==10) ? ex_mem_alu :
            (forward_c==01) ? wb_data    : id_ex_rd3;
```

Without `forward_c`, this kind of code would be wrong:

```
ADDI x13, x0, 0      # x13 written
MAC  x13, x14, x15   # x13 read as accumulator + written
MAC  x13, x14, x15   # ← needs the previous MAC's x13 *immediately*
```

The second MAC starts EX one cycle after the first. The first MAC's
result is in EX/MEM at exactly that moment. Without `forward_c`, the
second MAC would read the stale `x13` from the regfile and the
accumulator would be wrong. With `forward_c`, the wire from EX/MEM
delivers the fresh value just in time.

## When the load-use stall is necessary anyway

Forwarding can deliver an EX/MEM or MEM/WB value into EX. But it can't
deliver an EX-stage *output* into the same cycle's EX *input* —
combinational loops don't exist in pipelines. So if a load is in EX and
its result is needed by the very next instruction's EX, **no forwarding
mux can save you**. That's why the load-use case stalls for one cycle.
After the stall the load is in MEM/WB, the dependent is in EX, and
`forward_b=01` (or `forward_a=01`) does the rest. See
[`03_hazards_and_stalls.md`](03_hazards_and_stalls.md).

## Why we still need internal write-then-read in the regfile

Forwarding handles producer-consumer pairs that are 1 or 2 instructions
apart. But what about exactly **3** instructions apart?

```
LW   x14, 0(x10)     # WB at cycle N
???                  # cycle N+1
???                  # cycle N+2
MAC  ..., x14, ...   # ID at cycle N (before WB completes)? No — at cycle N+ something
```

Actually the 3-apart case is reached *because of* the load-use stall.
After we stall a MAC by 1 cycle, the producing LW that's 2 apart from
MAC is in WB exactly when MAC is in ID, **reading the regfile**.

Without help, the regfile read would see the *old* value because the
write hasn't completed yet. The fix is **internal forwarding inside the
register file**:

```verilog
assign rd1 = (rs1 == 0) ? 0 :
             (reg_write && rd == rs1) ? write_data : regs[rs1];
```

If the destination of the in-progress WB matches the rs1 being read,
return `write_data` directly. This is sometimes drawn as a tiny mux
inside the regfile in textbook diagrams. It's why `reg_file.v` is one
of the more "feature-ful" looking modules. See [`05_register_file_design.md`](05_register_file_design.md).

## Putting it all together — the full forwarding picture

For each EX-stage operand the pipeline asks, in priority order:

1. Is the producer **right in front of me** (EX/MEM)? → use that.
2. Is the producer **two ahead of me** (MEM/WB)? → use that.
3. Is the producer **exactly three ahead** (writing the regfile this
   cycle)? → internal regfile forwarding handles it.
4. Otherwise the value has long since been committed to the regfile →
   normal read.

The first two are the explicit forwarding muxes (`forward_a/b/c`); the
third is hidden inside the regfile; the fourth is the default case
(`forward_x = 00`).

## Mapping back to the RTL

- `forwarding_unit.v` — produces the three 2-bit `forward_*` signals.
- `riscv_top.v`, around the `// EX stage` comment — the three muxes
  driven by those signals.
- `reg_file.v` lines 32–37 — the internal write-then-read forwarding.

## Why this matters for the FYP

Forwarding is what lets dense MAC sequences (the GEMM kernels of a
transformer layer) run at near-peak rate. The FYP's systolic-array
extension will replace the single MAC with many parallel ones; the
forwarding paths developed here become the model for the per-MAC
register bypass network inside the array.
