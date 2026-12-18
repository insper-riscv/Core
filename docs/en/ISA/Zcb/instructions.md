# Zcb Extension: Instructions

Chapter 28 of the manual (["Zc*" Extension for Code Size Reduction](https://docs.riscv.org/reference/isa/v20260120/unpriv/zc.html)), section 28.8.

This document gathers what the RISC-V manual requires from the `Zcb` extension on RV32. The implementation in the Core is in [description.md](description.md).

## 1. Overview

`Zcb` adds to `Zca` byte and half word loads and stores and short operations on one register. The registers are `x8` to `x15`.

## 2. Encoding

| Instruction | [1:0] | [15:13] | Equivalent to |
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

## 3. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 28 | 28.8 | Zcb |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
