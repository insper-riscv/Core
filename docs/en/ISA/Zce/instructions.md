# Zce Extension: Instructions

Chapter 28 of the manual (["Zc*" Extension for Code Size Reduction](https://docs.riscv.org/reference/isa/v20260120/unpriv/zc.html)).

This document gathers what the RISC-V manual requires of the `Zce` group. The source is the unprivileged ISA manual v20260120, section 28.3. The implementation in the Core is in [description.md](description.md).

## 1. Overview

`Zce` is the code size group for microcontrollers. It defines no instruction of its own: it is the name of the extensions it gathers.

## 2. Composition

| Base | Extensions of `Zce` |
| :--- | :--- |
| RV32 without `F` | `Zca`, `Zcb`, `Zcmp`, `Zcmt` |
| RV32 with `F` | `Zca`, `Zcb`, `Zcmp`, `Zcmt`, `Zcf` |
| RV64 | `Zca`, `Zcb`, `Zcmp`, `Zcmt` |

| Member | Contents | Document |
| :--- | :--- | :--- |
| `Zca` | 16-bit integer forms of the `C` extension | [Zca](../Zca/instructions.md) |
| `Zcb` | More loads, stores and short operations | [Zcb](../Zcb/instructions.md) |
| `Zcmp` | `cm.push`, `cm.pop`, `cm.popret`, `cm.popretz`, `cm.mva01s` and `cm.mvsa01` | [Zcmp](../Zcmp/instructions.md) |
| `Zcmt` | `cm.jt`, `cm.jalt` and the `jvt` CSR | [Zcmt](../Zcmt/instructions.md) |

`Zcmop` is not part of `Zce`.

## 3. Dependencies

The members bring `Zicsr` along (through `Zcmt`). The multiplication and bit extension instructions that `Zcb` compresses only exist with the corresponding extension (`Zmmul` for `c.mul`, `Zbb` for `c.sext.b`, `c.zext.h` and `c.sext.h`, and `Zba` for `c.zext.w`, which is RV64 only).

## 4. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 28 | 28.3 | Zce |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
