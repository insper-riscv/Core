# Zcmop Extension: Instructions

Chapter 9 of the manual (["Zimop" Extension for May-Be-Operations](https://docs.riscv.org/reference/isa/v20260120/unpriv/zimop.html)), section 9.1.

The implementation in the Core is in [description.md](description.md).

## 1. Overview

`Zcmop` defines eight 16-bit operations reserved for future use, `c.mop.n`, with odd `n` from 1 to 15. A later extension may redefine them to read `x[n]`.

## 2. Encoding

`c.mop.n` takes the reserved encoding of `c.lui` with immediate zero and `rd = xn`.

| Bits | [15:13] | [12:11] | [10:8] | [7] | [6:2] | [1:0] |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Value | `011` | `00` | `n[3:1]` | `1` | `00000` | `01` |

## 3. Semantics

Without another extension that redefines it, `c.mop.n` writes no register and no memory.

## 4. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 9 | 9.1 | "Zcmop" Compressed May-Be-Operations Extension, Version 1.0 |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
