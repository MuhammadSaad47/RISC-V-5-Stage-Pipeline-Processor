# 02 — Instruction Set Architecture (ISA) and Encoding

## What an ISA is

The **Instruction Set Architecture** is the contract between hardware
and software. It tells the compiler/assembler what instructions exist,
how they are encoded as bits, and what each one is supposed to do. Our
ISA is a subset of **RV32I** (the 32-bit base integer ISA of RISC-V)
plus exactly one custom instruction: **MAC**.

We chose RISC-V because it is a clean, modern, openly-licensed ISA whose
*custom-0* opcode space is reserved exactly for projects like ours — adding
new instructions without touching the standard ones.

## Instruction formats we support

Every RISC-V instruction is 32 bits. Different formats lay out the bits
differently:

```
R-type (register-register):
 31         25 24    20 19    15 14  12 11     7 6        0
+-------------+--------+--------+------+--------+----------+
|   funct7    |  rs2   |  rs1   |fnct3 |   rd   |  opcode  |
+-------------+--------+--------+------+--------+----------+

I-type (register-immediate / loads):
 31                  20 19    15 14  12 11     7 6        0
+----------------------+--------+------+--------+----------+
|       imm[11:0]      |  rs1   |fnct3 |   rd   |  opcode  |
+----------------------+--------+------+--------+----------+

S-type (stores):
 31         25 24    20 19    15 14  12 11     7 6        0
+-------------+--------+--------+------+--------+----------+
|  imm[11:5]  |  rs2   |  rs1   |fnct3 |imm[4:0]|  opcode  |
+-------------+--------+--------+------+--------+----------+

B-type (branches):
 31     25  24    20 19    15 14  12 11    7   6        0
+---------+--------+--------+------+--------+----------+
|imm[12|  |  rs2   |  rs1   |fnct3 |imm[4:1 |  opcode  |
| 10:5]   |        |        |      |  | 11] |          |
+---------+--------+--------+------+--------+----------+
```

Why this matters: every format puts `rs1` in bits **19:15** and `rs2`
(when present) in bits **24:20**. This is deliberate — the register file
read ports can be wired to those bit positions **without** waiting for
the opcode to be decoded. That parallelism is what makes the ID stage
fit into one cycle.

## Instructions we implement

| Mnemonic | Format | Opcode    | funct3 | funct7    | Action                       |
|----------|--------|-----------|--------|-----------|------------------------------|
| ADD      | R      | `0110011` | `000`  | `0000000` | rd ← rs1 + rs2               |
| SUB      | R      | `0110011` | `000`  | `0100000` | rd ← rs1 − rs2               |
| AND/OR/XOR | R    | `0110011` | 7/6/4  | `0000000` | bitwise                      |
| SLL/SRL/SRA | R   | `0110011` | 1/5/5  | 0/0/0x20  | shifts                       |
| SLT/SLTU  | R     | `0110011` | 2/3    | `0000000` | set-less-than                |
| ADDI/ANDI/… | I   | `0010011` | …      | —         | rd ← rs1 ⊙ imm               |
| LW       | I      | `0000011` | `010`  | —         | rd ← Mem[rs1+imm]            |
| SW       | S      | `0100011` | `010`  | —         | Mem[rs1+imm] ← rs2           |
| BEQ/BNE  | B      | `1100011` | 0/1    | —         | branch if rs1 ==/!= rs2      |
| **MAC**  | **R**  | **`0001011`** (custom-0) | **`000`** | **`0000000`** | **rd ← rd + rs1 × rs2** |

Look at `control_unit.v` lines around the `case (opcode)` block — it
just maps each of these opcodes to the right control signals.

## The custom MAC encoding (and why it lives in custom-0)

RISC-V reserves four opcode slots for non-standard extensions:
`0001011`, `0101011`, `1011011`, `1111011`. The first one, `0x0B`, is
called **custom-0** and is the conventional spot for the very first
custom instruction added by a vendor or project. So that's where MAC
lives.

```
mac x13, x14, x15

 31         25 24    20 19    15 14  12 11     7 6        0
+-------------+--------+--------+------+--------+----------+
|   0000000   | 01111  | 01110  | 000  | 01101  |  0001011 |
+-------------+--------+--------+------+--------+----------+
                rs2=15   rs1=14         rd=13   custom-0

= 0000_0000_1111_0111_0000_0110_1000_1011
= 0x00F7068B
```

Two design choices to remember:

1. **R-type format** — even though the semantics involve a "third
   source" (the previous value of `rd`), MAC stays a pure R-type. The
   third operand is implicit: it is whatever is currently in the register
   named by the `rd` field. Saving the encoding from carrying a 4th
   register field keeps it 32 bits like every other instruction and the
   instruction memory wiring unchanged.
2. **funct3 = 000, funct7 = 0000000** — the simplest possible variant of
   MAC. We left the rest of the funct space free so the FYP can add
   things like saturating MAC, signed/unsigned MAC, vector MAC, etc.,
   without changing the opcode.

## Hand-assembly of the test program

Each line of `sim/program.hex` corresponds to one instruction. To make
sure the assembly is right, work the bits out by hand and compare with
the hex on paper:

```
addi x10, x0, 0   →  imm=0,   rs1=0,  rd=10  →  0x00000513
lw   x14, 0(x10)  →  imm=0,   rs1=10, rd=14  →  0x00052703
mac  x13, x14, x15→  rs1=14,  rs2=15, rd=13  →  0x00F7068B
sw   x13, 32(x0)  →  imm=32,  rs1=0,  rs2=13 →  0x02D02023
```

That's the kind of line-by-line check the panel will probably ask for
during the viva.

## Why `imm_gen.v` looks weird for B-type

Because B-type immediates encode bit 12 in instruction bit 31, bit 11 in
bit 7, bits 10:5 in 30:25, and bits 4:1 in 11:8 — a deliberate
scrambling so that R-type and B-type share register-field positions.
Our `imm_gen.v` reassembles them in the right order:

```verilog
imm = {{19{instr[31]}}, instr[31], instr[7],
       instr[30:25], instr[11:8], 1'b0};
```

The trailing `1'b0` is because branch offsets are always multiples of 2,
so the lowest bit is implied.

## Summary

- We support 1 custom + ~15 standard RV32I instructions, enough to write
  a real program (loads, stores, math, branches, MAC).
- The encodings reuse RISC-V's clean field positions, which keeps the
  control path small.
- The MAC instruction sits in custom-0 (`0x0B`), leaving room for
  future variants in the rest of its `funct3`/`funct7` space.
