# 06 — The Custom MAC Extension and the FYP Link

This is the **only** non-standard piece of the CPU. Everything else
(ALU, regfile, pipeline, hazard, forwarding) is textbook RV32I. The MAC
extension is what makes this project an *AI-accelerator preview* rather
than a generic CPU.

## What MAC does

```
MAC rd, rs1, rs2     ⇒     rd ← rd + rs1 × rs2
```

In one instruction, you get a 32-bit signed multiply + 32-bit add into
a register-resident accumulator. This is the **fundamental kernel of
every transformer matrix multiply**. Specifically, every output of a
matrix-multiply C = A × B looks like:

```
C[i,j] = Σ_k A[i,k] · B[k,j]
```

That sum is exactly a sequence of MACs. Self-attention's `Q·Kᵀ`,
attention-weights × `V`, and the feed-forward layer's `xWᵀ` are all
built from this loop. Cut MACs and you cut transformer compute.

## Why a single instruction is meaningful

Without MAC, the same loop body would compile to two instructions:

```
mul   t0, rs1, rs2     # M-extension: t0 = rs1 * rs2
add   rd, rd, t0       # rd = rd + t0
```

That's **2× the instructions, 2× the register pressure, ~2× the energy
per useful op**. For a transformer with billions of FLOPs that gap
becomes the difference between feasible and infeasible on edge devices.
Modern AI accelerators (Apple ANE, Google TPU, Tenstorrent Wormhole,
Tesla DOJO) all expose MAC-style instructions for exactly this reason.

## The encoding choice

```
opcode  funct3  funct7    format     fields used
0x0B    000     0000000   R-type     rd, rs1, rs2
```

- **`0x0B` is RISC-V *custom-0***: the spec reserves it for project-
  defined extensions. Standard tools won't conflict with it.
- **R-type** keeps the register-field positions the same as ADD/SUB,
  so the regfile read ports don't need new wiring.
- **`funct3 = 000`, `funct7 = 0000000`** is the simplest variant. The
  remaining 7 + 128 = lots of variants in this opcode are reserved for
  the FYP to add things like:

  | future variant | semantics |
  |----------------|-----------|
  | MAC.S          | saturating MAC (clamps overflow) |
  | MAC.U          | unsigned MAC |
  | MAC8           | 4× INT8 MAC packed in one 32-bit word |
  | VMAC           | vector MAC over a vector register file |
  | MMAC           | tile/matrix MAC into the systolic array |

## How MAC integrates with the pipeline

```
                     EX stage
       ┌─────────────────────────────────────┐
       │                                     │
   a   │           ┌────────┐                │
       │  forward  │  ALU   │  alu_result    │
   b   │  muxes →  └────────┘  ──────┐       │
       │                              ▼       │
       │                            ┌────┐  ex_result
       │           ┌────────┐       │ M  │   ───────►   EX/MEM.alu
   c   │  →        │  MAC   │ ─────►│ U  │    is_mac mux
       │           │ unit   │       │ X  │
       │           └────────┘       └────┘
       └─────────────────────────────────────┘
```

The MAC unit lives **next to the ALU**, not inside it. They run in
parallel; an `is_mac` mux (1 bit, set by the control unit when the
opcode is `0x0B`) picks the right output for the EX/MEM register.

```verilog
wire [31:0] ex_result = id_ex_is_mac ? mac_result : alu_result;
```

The downstream stages (MEM, WB) don't even know MAC exists — they just
write `ex_result` to the destination register like any other R-type.

## Inside the MAC unit

```verilog
module mac_unit(
    input  [31:0] a,
    input  [31:0] b,
    input  [31:0] acc,
    output [31:0] result
);
    assign result = acc + (a * b);
endmodule
```

That's it. One line. On an FPGA, this synthesizes to a single DSP slice
(or a few of them, since the multiplier here is 32×32 → 32 — a real
implementation would use 16-bit operands and a wider accumulator). The
synthesizer recognizes the `acc + (a*b)` pattern and maps it to the
hardwired multiply-add path that DSP slices have for exactly this
purpose.

## What makes MAC "expensive" for the rest of the CPU

Even though the MAC unit itself is one line, plugging it into the
pipeline correctly required changes throughout the rest of the design:

| Component       | Change                                              |
|-----------------|-----------------------------------------------------|
| `control_unit`  | New opcode case → asserts `is_mac`, `reg_write`     |
| `reg_file`      | New 3rd read port (`rd3`)                           |
| `forwarding_unit` | New `forward_c` mux                               |
| `hazard_unit`   | New clause: stall if MAC's `rd` matches a load's destination |
| Top-level       | New `rs3` wire, new `alu_c` forwarding mux, new `is_mac` ex_result mux |

This is the lesson of custom ISA extensions in real life: the
functional unit is the easy part; the pipeline integration is the
expensive part. We solved every piece of it.

## How this preview maps onto the FYP

Our project is the **scalar single-MAC** version. The FYP roadmap turns
this into a real transformer accelerator in three steps:

### Step 1 — Vector MAC (VMAC)
Add a vector register file (e.g. 8 lanes × 32 bits) and an instruction
that performs 8 MACs per cycle into a vector accumulator. The opcode
stays in custom-0; only `funct3`/`funct7` distinguish it from scalar
MAC. Forwarding paths multiply by the lane count.

### Step 2 — Systolic array (MMAC)
Replace the single `mac_unit.v` with an N×N grid of MAC cells. One
instruction kicks off a matrix-tile MAC; the array runs autonomously
for N cycles producing N² results. This is the same architecture as
Google's TPU systolic array.

### Step 3 — INT8 quantization
For inference, transformer weights are typically INT8 with a per-tensor
scale factor. The MAC datapath becomes 8-bit × 8-bit → 32-bit
accumulator, four times wider per cycle on the same hardware. This is
where the FYP's DSP module enters: scale-and-quantize wrappers around
the MAC array.

At every step the **CPU side** of the interface stays the same: the
core decodes a custom-0 opcode, reads three register operands, and
writes one. The hard parts (vector registers, systolic array, INT8
math) plug in beneath the same architectural interface this project
already established.

## What you should know cold for the viva

- **What is MAC?** A single-instruction multiply-accumulate.
- **Why does it matter for transformers?** Transformer compute is
  ≈ 99% MACs in matrix multiplies.
- **Why custom-0?** RISC-V reserves it for non-standard extensions.
- **Why R-type?** Keeps regfile field positions identical to ADD/SUB.
- **Why a third read port?** MAC reads `rd` (the previous accumulator).
- **What broke and what we fixed?** Forwarding gained a `forward_c`
  path; hazard unit gained a `rs3` check; reg file gained an `rd3`
  port; top-level gained an `is_mac` ex_result mux.
- **How does this scale to the FYP?** Same opcode, more lanes (vector
  MAC), then a 2D array (matrix MAC), then quantized to INT8.

That's the elevator-pitch story this project tells.
