# Zcmp Extension: Instructions

Chapter 28 of the manual (["Zc*" Extension for Code Size Reduction](https://docs.riscv.org/reference/isa/v20260120/unpriv/zc.html)), section 28.9.

This document gathers what the RISC-V manual requires from the `Zcmp` extension on RV32. The implementation in the Core is in [description.md](description.md).

## 1. Overview

`Zcmp` does function prologues and epilogues and two register moves with 16-bit instructions. The encodings sit in the space of `c.fsdsp`, which `Zcd` takes, so `Zcmp` does not live with `D`.

## 2. Encoding

All sit in quadrant `10`.

| Instruction | [15:13] | [12:8] | What it does |
| :--- | :--- | :--- | :--- |
| `cm.push {rlist}, -adj` | `101` | `11000` | Stores `ra` and the `s` registers of the list on the stack and lowers `sp` by `adj` |
| `cm.pop {rlist}, adj` | `101` | `11010` | Restores the registers and raises `sp` by `adj` |
| `cm.popretz {rlist}, adj` | `101` | `11100` | Like `cm.pop`, then `a0 = 0` and `ret` |
| `cm.popret {rlist}, adj` | `101` | `11110` | Like `cm.pop`, then `ret` |
| `cm.mvsa01 r1s, r2s` | `101` | `011` + `r1s'[2:1]` | `s_r1s = a0` and `s_r2s = a1`, with `r1s` and `r2s` different (bits [6:5] = `01`) |
| `cm.mva01s r1s, r2s` | `101` | `011` + `r1s'[2:1]` | `a0 = s_r1s` and `a1 = s_r2s` (bits [6:5] = `11`) |

## 3. Register List and Stack

The list (`rlist` from 4 to 15) holds `ra` and `s0` to `s_n` (`rlist` 15 includes `s0` to `s11`). The adjustment `adj` is 16, 32, 48 or 64 by the size of the list, plus 0, 16, 32 or 48 (`spimm`). On the stack `ra` sits at the lowest address and the highest numbered `s` register at the top, next to the old `sp`.

## 4. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 28 | 28.9 | Zcmp |
| 28 | 28.13 | PUSH/POP register instructions |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
