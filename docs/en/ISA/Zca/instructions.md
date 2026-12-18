# Zca Extension: Instructions

Chapter 28 of the manual (["Zc*" Extension for Code Size Reduction](https://docs.riscv.org/reference/isa/v20260120/unpriv/zc.html)).

This document gathers what the RISC-V manual requires from the `Zca` extension on RV32. The source is the unprivileged ISA manual v20260120. The implementation in the Core is in [description.md](description.md).

## 1. Overview

The compressed instructions have 16 bits and each one is equivalent to a 32-bit instruction. Bits [1:0] different from `11` mark a 16-bit instruction. With them, instructions are aligned to 2 bytes (`IALIGN` 16) and a 32-bit instruction may start in the middle of a word. `Zca` gathers the integer forms of the `C` extension.

## 2. Encoding

| Instruction | [1:0] | [15:13] | Equivalent to | Reserved encoding |
| :--- | :--- | :--- | :--- | :--- |
| `c.addi4spn` | 00 | 000 | `addi rd', x2, imm` | immediate zero |
| `c.lw` | 00 | 010 | `lw rd', imm(rs1')` |  |
| `c.sw` | 00 | 110 | `sw rs2', imm(rs1')` |  |
| `c.addi`, `c.nop` | 01 | 000 | `addi rd, rd, imm` |  |
| `c.jal` | 01 | 001 | `jal x1, imm` |  |
| `c.li` | 01 | 010 | `addi rd, x0, imm` |  |
| `c.addi16sp` | 01 | 011 | `addi x2, x2, imm` | immediate zero |
| `c.lui` | 01 | 011 | `lui rd, imm` | immediate zero |
| `c.srli`, `c.srai`, `c.slli` | 01 and 10 | 100 and 000 | shift by immediate | shift bit 5 set |
| `c.andi`, `c.sub`, `c.xor`, `c.or`, `c.and` | 01 | 100 | the operation of the same name |  |
| `c.j` | 01 | 101 | `jal x0, imm` |  |
| `c.beqz`, `c.bnez` | 01 | 110 and 111 | `beq`, `bne` against `x0` |  |
| `c.lwsp` | 10 | 010 | `lw rd, imm(x2)` | `rd = x0` |
| `c.swsp` | 10 | 110 | `sw rs2, imm(x2)` |  |
| `c.jr`, `c.jalr` | 10 | 100 | `jalr x0`, `jalr x1` | `c.jr` with `rs1 = x0` |
| `c.mv`, `c.add` | 10 | 100 | `add` |  |
| `c.ebreak` | 10 | 100 | `ebreak` |  |

The primed registers are `x8` to `x15`.

## 3. Rules

The all zero 16-bit word is illegal. The link address of `c.jal` and `c.jalr` is `pc + 2`. Jumps and branches accept targets that are multiples of 2, and the misaligned instruction address exception does not occur.

## 4. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 27 | 27 | "C" Extension for Compressed Instructions, Version 2.0 |
| 28 | 28.5 | Zca |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
