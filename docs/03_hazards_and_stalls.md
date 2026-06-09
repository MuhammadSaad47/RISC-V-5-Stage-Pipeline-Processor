# 03 — Pipeline Hazards and How We Solve Them

A **hazard** is anything that would make the pipeline produce a wrong
result if it ran at full speed. There are three classical kinds; our
core deals with all three.

| Type        | Cause                                   | Our fix                       |
|-------------|-----------------------------------------|-------------------------------|
| **Data**    | Instruction needs the result of an earlier instruction that hasn't finished | **Forwarding** (free, no stall) — see [`04_forwarding.md`](04_forwarding.md) |
| **Load-use**| A load's result is needed by the *very next* instruction (forwarding alone is too late) | **Stall 1 cycle**, then forward from MEM/WB |
| **Control** | Branch decision unknown when next fetch happens | **Resolve in EX, flush 2 instructions** |

Below, each one in detail.

---

## 1. Data hazards (RAW — Read After Write)

```
ADD  x5, x6, x7        # produces x5 in EX (cycle N)
SUB  x9, x5, x10       # needs x5 in EX (cycle N+1)
```

Without help, the SUB would read the **stale** x5 from the register file
in its ID stage (cycle N), because the ADD hasn't written x5 back yet
(WB happens in cycle N+3). The fix is to **forward** ADD's EX result
directly into SUB's EX inputs in cycle N+1. No stall is needed. See
[`04_forwarding.md`](04_forwarding.md) for the full circuit.

## 2. Load-use hazards (the special case)

```
LW   x5,  0(x6)        # x5 produced at MEM (cycle N+1)
ADD  x9, x5, x10       # x5 needed at EX  (cycle N+1)  ← too early!
```

The load's data only exists *after* the MEM stage, but the ADD wants it
*at the start of* its EX stage — same cycle. Forwarding can't go
backwards in time, so we stall the pipeline for 1 cycle:

```
            cycle:  N      N+1    N+2    N+3
   LW           :  IF  ID  EX     MEM    WB
   ADD          :      IF  ID    [stall] EX    ← now MEM/WB→EX forward works
                                           ↑
                                  bubble injected here
```

How it works in the RTL:

- `hazard_unit.v` watches the ID/EX register every cycle. If it sees
  `id_ex_mem_read=1` AND the destination of that load matches an `rs1`
  or `rs2` (or, for MAC, `rd`) of the instruction currently in IF/ID,
  it asserts `pc_write=0`, `if_id_write=0`, and `ctrl_flush=1`.
- `pc_write=0` freezes the PC, so IF doesn't advance.
- `if_id_write=0` freezes the IF/ID register, so the dependent
  instruction stays in ID.
- `ctrl_flush=1` zeroes all the control signals going into ID/EX, so EX
  next cycle sees a NOP — that's the bubble.

By cycle N+2 the load's data is in MEM/WB, the dependent ADD is in EX,
and the standard forwarding mux delivers the value just in time.

### Why MAC adds a special case

A normal RISC-V instruction has at most two source registers (`rs1`,
`rs2`). MAC reads three (`rs1`, `rs2`, and `rd`, since the accumulator
is `rd` itself). So our hazard detection has an extra clause:

```verilog
if (id_ex_mem_read && (id_ex_rd != 0) &&
   ( (id_ex_rd == if_id_rs1) ||
     (id_ex_rd == if_id_rs2) ||
     (if_id_is_mac && (id_ex_rd == if_id_rd)) ))
   stall;
```

The third condition means: *if the instruction currently being decoded
is a MAC and its `rd` matches the LW's destination, stall.* Without it,
a sequence like:

```
LW  x13, 0(x4)
MAC x13, x5, x6     # also reads x13 as the accumulator!
```

would read the wrong accumulator value. Our test program doesn't trigger
this case (because the MACs always read freshly-loaded `x14`/`x15`), but
the FYP's transformer kernels often will, so we built it in.

## 3. Control hazards (branches)

```
BEQ  x1, x2, target        # branch decided in EX (cycle N+2)
ADD  ...                   # already in IF (cycle N+1)
SUB  ...                   # already in ID (cycle N+2)
```

While the branch is still in EX deciding whether to jump, the IF and ID
stages have already speculatively fetched the *fall-through* instructions.
If the branch is taken, those two are wrong and must be killed.

How it works in the RTL:

- `branch_taken` is computed in EX combinationally from `id_ex_branch`
  and the ALU's `zero` flag (BEQ) or its negation (BNE).
- When `branch_taken=1`:
  1. The PC mux (`pc_in = branch_taken ? branch_target : pc_plus4`)
     redirects the next fetch to the branch target.
  2. The IF/ID register is overwritten with NOP (`32'h00000013`).
  3. `flush_ctrl = ctrl_flush | branch_taken` zeroes the control signals
     going into ID/EX.

So both the speculatively-fetched instructions are turned into NOPs at
the same posedge — a 2-cycle penalty per taken branch.

### Why we resolve branches in EX, not ID

Resolving in ID would shave 1 cycle off the penalty, but it would mean
the branch decision logic is on the critical path of the ID stage.
Industry pipelines that do this (and our FYP eventually will) add a
small **branch predictor** to hide the latency entirely. For a course
project, EX-stage resolution is the standard textbook design and we
match it.

## How the three fixes interact

- A taken branch and a load-use stall **cannot happen at the same
  posedge** in our pipeline: a branch instruction is not a load
  (`mem_read=0`), so `id_ex_mem_read` and `id_ex_branch` cannot both be
  1. The two fix-up paths therefore never collide.
- A branch flush *is* enough to kill two wrong instructions because at
  EX time, exactly two have been speculatively fetched (one in IF, one
  in ID).
- A load-use stall freezes IF + IF/ID + ID/EX (becomes NOP) for one
  cycle. The pipeline never *runs backward* — bubbles propagate forward
  toward MEM and WB and harmlessly disappear.

## Performance cost in our test program

| Source              | Cycles lost |
|---------------------|-------------|
| Pipeline fill       | 4           |
| Load-use stalls (1 per MAC × 4) | 4 |
| Branch flushes      | 0 (no branches in this program) |
| **Total**           | **8 extra cycles on top of 16 instructions = 24 cycles** |

That's a CPI of **24/16 ≈ 1.50**. The FYP's wider memory front-end
(vector loads, prefetch) will reclaim almost all 4 of those load-use
stalls.
