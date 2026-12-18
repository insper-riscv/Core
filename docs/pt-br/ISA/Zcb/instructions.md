# Extensão Zcb: Instruções

Capítulo 28 do manual (["Zc*" Extension for Code Size Reduction](https://docs.riscv.org/reference/isa/v20260120/unpriv/zc.html)), seção 28.8.

Este documento reúne o que o manual do RISC-V exige da extensão `Zcb` no RV32. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

A `Zcb` acrescenta à `Zca` loads e stores de byte e meia palavra e operações curtas sobre um registrador. Os registradores são `x8` a `x15`.

## 2. Codificação

| Instrução | [1:0] | [15:13] | Equivale a |
| :--- | :--- | :--- | :--- |
| `c.lbu` | 00 | 100 | `lbu` |
| `c.lhu` | 00 | 100 | `lhu` |
| `c.lh` | 00 | 100 | `lh` |
| `c.sb` | 00 | 100 | `sb` |
| `c.sh` | 00 | 100 | `sh` |
| `c.zext.b` | 01 | 100 | `andi rd, rd, 255` |
| `c.sext.b` | 01 | 100 | `sext.b` (Zbb) |
| `c.zext.h` | 01 | 100 | `zext.h` (Zbb) |
| `c.sext.h` | 01 | 100 | `sext.h` (Zbb) |
| `c.not` | 01 | 100 | `xori rd, rd, -1` |
| `c.mul` | 01 | 100 | `mul` (Zmmul) |

## 3. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 28 | 28.8 | Zcb |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
