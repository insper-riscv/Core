# Zca, Zcb and Zcmop: Instructions

Chapters "C" and "Zc*" of the unprivileged ISA manual (version 20260120). The implementation in the Core is in [description.md](description.md).

## 1. Overview

A compressed instruction has 16 bits and each one stands for a 32-bit instruction. Bits [1:0] other than `11` mark a 16-bit instruction. With them, instructions are aligned to 2 bytes (`IALIGN` 16) and a 32-bit instruction may start in the middle of a word.

| Extension | Content | Requires |
| :--- | :--- | :--- |
| `Zca` | The integer forms of the `C` extension | none |
| `Zcb` | More short loads, stores and operations | `Zca` |
| `Zcmop` | The 8 `c.mop.n` operations | `Zca` |

## 2. Zca

| Instruction | Stands for | Reserved encoding |
| :--- | :--- | :--- |
| `c.addi4spn` | `addi rd', x2, imm` | zero immediate |
| `c.lw`, `c.sw` | `lw`, `sw` on `x8` to `x15` | |
| `c.addi`, `c.li` | `addi` | |
| `c.addi16sp` | `addi x2, x2, imm` | zero immediate |
| `c.lui` | `lui` | zero immediate |
| `c.srli`, `c.srai`, `c.slli` | shift by immediate | shift amount bit 5 set on RV32 |
| `c.andi`, `c.sub`, `c.xor`, `c.or`, `c.and` | the operation of the same name | |
| `c.jal`, `c.j` | `jal x1`, `jal x0` | |
| `c.beqz`, `c.bnez` | `beq`, `bne` against `x0` | |
| `c.lwsp`, `c.swsp` | `lw`, `sw` on `x2` | `c.lwsp` with `rd = x0` |
| `c.jr`, `c.jalr` | `jalr x0`, `jalr x1` | `c.jr` with `rs1 = x0` |
| `c.mv`, `c.add` | `add` | |
| `c.ebreak` | `ebreak` | |

The all-zero 16-bit word is illegal. The link address of `c.jal` and `c.jalr` is `pc + 2`.

## 3. Zcb

| Instruction | Stands for | Requires |
| :--- | :--- | :--- |
| `c.lbu`, `c.lhu`, `c.lh`, `c.sb`, `c.sh` | the load or store of the same name | |
| `c.zext.b` | `andi rd, rd, 255` | |
| `c.not` | `xori rd, rd, -1` | |
| `c.mul` | `mul` | `Zmmul` |
| `c.sext.b`, `c.zext.h`, `c.sext.h` | the instruction of the same name | `Zbb` |

## 4. Zcmop

`c.mop.n`, with odd `n` from 1 to 15, takes the reserved encoding of `c.lui` with a zero immediate and `rd = xn`. Without another extension that redefines it, it writes neither register nor memory.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
