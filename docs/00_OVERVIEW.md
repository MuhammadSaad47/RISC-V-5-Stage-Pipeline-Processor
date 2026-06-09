# Project Documentation — Index

This folder explains every concept used in the project, one topic per file.
Read top to bottom to learn the design, or jump straight to the file you
need to revise before the presentation.

## Reading order

| #  | File                                  | Read this when you want to know …                |
|----|---------------------------------------|--------------------------------------------------|
| 01 | [pipeline.md](01_pipeline.md)         | What the 5 stages are and what flows where       |
| 02 | [isa_and_encoding.md](02_isa_and_encoding.md) | Which instructions we support and how they are encoded |
| 03 | [hazards_and_stalls.md](03_hazards_and_stalls.md) | Why pipelines need hazard logic, and what ours does |
| 04 | [forwarding.md](04_forwarding.md)     | How forwarding eliminates most stalls, and why we have **3** forwarding muxes |
| 05 | [register_file_design.md](05_register_file_design.md) | Why our register file has 3 read ports and a write-before-read mux |
| 06 | [mac_extension.md](06_mac_extension.md) | The custom MAC instruction and its link to the FYP transformer accelerator |
| 07 | [memory_system.md](07_memory_system.md) | Instruction memory, data memory, and how `$readmemh` loads them |
| 08 | [file_map.md](08_file_map.md)         | A file-by-file map of the source tree            |

## One-page mental model

The CPU is a **5-stage in-order pipeline**:

```
┌────┐   ┌────┐   ┌────┐   ┌────┐   ┌────┐
│ IF │ → │ ID │ → │ EX │ → │MEM │ → │ WB │
└────┘   └────┘   └────┘   └────┘   └────┘
```

Each cycle, **one** new instruction enters IF and (in the steady state)
**one** instruction retires at WB. Anything that breaks this rhythm is a
*hazard* and is solved by either **forwarding** (free) or **stalling**
(1-cycle penalty) or **flushing** (2-cycle penalty for branches).

We add one new instruction to the standard RV32I pipeline:

```
MAC rd, rs1, rs2     // rd  ←  rd + rs1 × rs2
```

This is the seed of the FYP's transformer GEMM engine. Because it reads
**three** source registers (rs1, rs2, and rd), every standard pipeline
mechanism (regfile read ports, forwarding muxes, hazard checks) had to
be extended by one. Each docs file explains its slice of that change.

## What you should be able to defend in the viva

1. Why pipelining gives speed-up but creates hazards. *(03)*
2. The exact difference between **forwarding** and **stalling**. *(04, 03)*
3. Why MAC needs a **third** read port and a **third** forwarding mux. *(05, 06)*
4. How a load-use hazard is detected one cycle and resolved the next. *(03, 04)*
5. The opcode-space choice for the custom MAC and what `funct3`/`funct7`
   mean in RISC-V. *(02, 06)*
6. How this CPU plugs into the FYP transformer accelerator. *(06)*
