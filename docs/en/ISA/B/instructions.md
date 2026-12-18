# B Extension: Instructions

Chapter 29 of the manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)), section 29.1.

The implementation in the Core is in [description.md](description.md).

## 1. Overview

`B` contains the three extensions below and no instruction of its own. `Zbc` and the `Zbk*` ones are not part of it.

| Extension | Instructions | Requirements |
| :--- | :--- | :--- |
| `Zba` | `sh1add`, `sh2add`, `sh3add` | [Zba](../Zba/instructions.md) |
| `Zbb` | `andn`, `orn`, `xnor`, `rol`, `ror`, `rori`, `rev8`, `clz`, `ctz`, `cpop`, `sext.b`, `sext.h`, `zext.h`, `orc.b`, `min`, `minu`, `max`, `maxu` | [Zbb](../Zbb/instructions.md) |
| `Zbs` | `bclr`, `bclri`, `bext`, `bexti`, `binv`, `binvi`, `bset`, `bseti` | [Zbs](../Zbs/instructions.md) |

## 2. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 29 | 29.1 | "B" Extension for Bit Manipulation, Version 1.0.0 |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
