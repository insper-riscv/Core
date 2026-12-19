# Zclsd Extension: Instructions

Chapter 35 of the manual (["Zilsd", "Zclsd" Extensions for Load/Store pair for RV32](https://docs.riscv.org/reference/isa/v20260120/unpriv/zilsd.html)), section 35.2.

This document gathers what the RISC-V manual requires of the `Zclsd` extension, which depends on `Zilsd` and `Zca`. The Core implementation is in [description.md](description.md).

## 1. Overview

16-bit forms of `ld` and `sd` on RV32. The encodings are those of `c.flw` and `c.fsw`, so `Zclsd` cannot coexist with `Zcf`.

## 2. Encoding

| Instruction | Quadrant and `funct3` | Offset | Restriction |
| :--- | :--- | :--- | :--- |
| `c.ld rd', imm(rs1')` | `00`, `011` | 0 to 248, multiple of 8 | `rd'` even, `x8` to `x14` |
| `c.sd rs2', imm(rs1')` | `00`, `111` | 0 to 248, multiple of 8 | `rs2'` even, `x8` to `x14` |
| `c.ldsp rd, imm(sp)` | `10`, `011` | 0 to 504, multiple of 8 | `rd` even; `x0` is reserved |
| `c.sdsp rs2, imm(sp)` | `10`, `111` | 0 to 504, multiple of 8 | `rs2` even; `x0` stores zero |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
