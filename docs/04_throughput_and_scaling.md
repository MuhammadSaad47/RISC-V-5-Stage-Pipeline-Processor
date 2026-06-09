# 04 — Architectural Scaling: From Scalar MAC to SIMD Array

This document provides a detailed mathematical breakdown of the arithmetic throughput and hardware area trade-offs when transitioning from the current project's baseline (32-bit scalar MAC) to the Final Year Project (FYP) architecture (INT8 SIMD Vector MAC).

This analysis explicitly ignores memory buffers (like the Scratchpad) and activation functions (like Softmax), focusing purely on the core mathematical datapath.

## 1. The Mathematical Throughput Calculation

To calculate the true arithmetic speedup, we must count the clock cycles required to compute exactly **4 Multiply-Accumulate (MAC) operations** on standard RISC-V software versus the FYP's proposed SIMD hardware.

The mathematical operation is a 4-element dot product:
`Accumulator = Accumulator + A[0]*B[0] + A[1]*B[1] + A[2]*B[2] + A[3]*B[3]`
*(Where A and B are 8-bit integers).*

### Scenario A: Standard RV32IM Software (The Baseline)

If a standard RISC-V CPU executes this in C code, the compiler will generate an assembly loop. Even if we highly optimize it by **unrolling the loop** to avoid branching overhead, the CPU still must process one instruction at a time:

```assembly
# Unrolled loop for 4 elements (A in a0, B in a1)
lbu t0, 0(a0)    # Load A[0] (1 cycle)
lbu t1, 0(a1)    # Load B[0] (1 cycle)
mul t2, t0, t1   # Multiply  (1 cycle)
add a2, a2, t2   # Accumulate(1 cycle)

lbu t0, 1(a0)    # Load A[1]
lbu t1, 1(a1)    # Load B[1]
mul t2, t0, t1   # Multiply
add a2, a2, t2   # Accumulate

lbu t0, 2(a0)    # Load A[2]
lbu t1, 2(a1)    # Load B[2]
mul t2, t0, t1   # Multiply
add a2, a2, t2   # Accumulate

lbu t0, 3(a0)    # Load A[3]
lbu t1, 3(a1)    # Load B[3]
mul t2, t0, t1   # Multiply
add a2, a2, t2   # Accumulate

addi a0, a0, 4   # Update A pointer (1 cycle)
addi a1, a1, 4   # Update B pointer (1 cycle)
```

**Total Cycles Required:**
*   4 Loads from A = 4 instructions
*   4 Loads from B = 4 instructions
*   4 Multiplications = 4 instructions
*   4 Additions = 4 instructions
*   2 Pointer updates = 2 instructions
*   *(Assuming branch/counter logic takes 2 instructions)*
*   **Total = ~20 Instructions (20 Clock Cycles)** to perform 4 MACs.

### Scenario B: The FYP Hardware (INT8 SIMD Vector MAC)

In the FYP, the software packs four 8-bit values into single 32-bit registers. The `v.mac4` custom instruction routes these 32-bit registers directly into an array of four 8x8 hardware multipliers that operate perfectly in parallel.

```assembly
v.mac4 acc_reg, reg_A_packed, reg_B_packed
```

**Total Cycles Required:**
*   4 Multiplications and 4 Additions occur simultaneously in hardware.
*   **Total = 1 Clock Cycle** to perform 4 MACs.

### The True Gain
$$Speedup = \frac{\text{Software Cycles}}{\text{Hardware Cycles}}$$
$$Speedup = \frac{20 \text{ cycles}}{1 \text{ cycle}} = 20\text{x}$$

This mathematically proves the **20x Raw Arithmetic Throughput Gain** independently of memory caching or non-linear functions. It is a direct result of packing operands and parallelizing multipliers.

## 2. Hardware Area Analysis (The Cost of Speed)

A panel will immediately ask: *"If you multiply throughput by 4x, doesn't that require 4x the FPGA silicon area?"*

The architectural brilliance of moving from the current project to the FYP is that **the area remains nearly identical**, thanks to INT8 Quantization.

### The Area of the Current Project (Scalar 32-bit MAC)
The `mac_unit.v` currently uses standard `*` and `+` operators on 32-bit wires. 
*   A 32x32-bit multiplier yields a 64-bit result.
*   On an FPGA, standard Digital Signal Processor (DSP) blocks are usually 18x18 or 25x18 bits.
*   To synthesize one 32x32 multiplier, the synthesis tool must cascade **three or four DSP slices** together, plus extra LUTs (Look-Up Tables) for the wide additions.

### The Area of the FYP (Vector 8-bit MAC)
The FYP switches to INT8. It requires four independent 8x8-bit multipliers.
*   An 8x8-bit multiplier yields only a 16-bit result and takes vastly less silicon.
*   Modern FPGA DSP slices include built-in SIMD modes. A single modern DSP block can often compute two 8x8 multiplications simultaneously. 
*   Therefore, four 8x8 multipliers can be packed into **just one or two DSP slices**, rather than the three/four required for a single 32-bit multiplier.

### Summary
By transitioning from 32-bit scalar operations (Current Project) to INT8 packed SIMD operations (FYP), the architecture delivers a **20x throughput speedup** while consuming **equivalent or fewer hardware DSP resources** on the FPGA. This is the ultimate justification for quantization in TinyML accelerator design.
