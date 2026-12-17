# Zbb: Instructions

This document gathers what the RISC-V manual requires from the `Zbb` extension on RV32. The source is the bit manipulation chapter of the [unprivileged manual v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). The implementation in the Core is in [description.md](description.md).

## 1. Semantics

| Instruction | `rd` |
| :--- | :--- |
| `andn rd, rs1, rs2` | $rs1 \land \lnot rs2$ |
| `orn rd, rs1, rs2` | $rs1 \lor \lnot rs2$ |
| `xnor rd, rs1, rs2` | $\lnot(rs1 \oplus rs2)$ |
| `rol rd, rs1, rs2` | $rs1$ rotated left by $rs2[4:0]$ |
| `ror rd, rs1, rs2` | $rs1$ rotated right by $rs2[4:0]$ or `shamt` |
| `rori rd, rs1, shamt` | $rs1$ rotated right by $rs2[4:0]$ or `shamt` |
| `rev8 rd, rs1` | the bytes of $rs1$ in reverse order |
| `clz rd, rs1` | leading zeros of $rs1$ (32 if $rs1 = 0$) |
| `ctz rd, rs1` | trailing zeros of $rs1$ (32 if $rs1 = 0$) |
| `cpop rd, rs1` | number of set bits of $rs1$ |
| `sext.b rd, rs1` | $rs1[7:0]$ sign-extended |
| `sext.h rd, rs1` | $rs1[15:0]$ sign-extended |
| `zext.h rd, rs1` | $rs1[15:0]$ zero-extended |
| `orc.b rd, rs1` | each byte becomes `0xFF` if it has a set bit and `0x00` otherwise |
| `min rd, rs1, rs2` | the signed minimum of $rs1$ and $rs2$ |
| `minu rd, rs1, rs2` | the unsigned minimum of $rs1$ and $rs2$ |
| `max rd, rs1, rs2` | the signed maximum of $rs1$ and $rs2$ |
| `maxu rd, rs1, rs2` | the unsigned maximum of $rs1$ and $rs2$ |

None of them raises an exception, and a write to `x0` is discarded. The latency of each instruction is the same for any operand value.

With `ISA_ZBKB = true`, the `zext.h` word is `pack` with `rs2 = x0` and Zbkb claims it, with the same result.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
