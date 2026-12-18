# Zbkb: Instructions

This document gathers what the RISC-V manual requires from the `Zbkb` extension on RV32. The source is the bit manipulation chapter of the [unprivileged manual v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). The implementation in the Core is in [description.md](description.md).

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
| `brev8 rd, rs1` | the bits of each byte of $rs1$ in reverse order |
| `pack rd, rs1, rs2` | $rs2[15:0]$ in the upper half and $rs1[15:0]$ in the lower |
| `packh rd, rs1, rs2` | $rs2[7:0]$ in byte 1 and $rs1[7:0]$ in byte 0 |
| `zip rd, rs1` | interleaves the bits of the lower and upper halves of $rs1$ |
| `unzip rd, rs1` | gathers the even bits in the lower half and the odd ones in the upper |

None of them raises an exception, and a write to `x0` is discarded. The latency of each instruction is the same for any operand value.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
