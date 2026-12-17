# Zbc: Instructions

This document gathers what the RISC-V manual requires from the `Zbc` extension on RV32. The source is the bit manipulation chapter of the [unprivileged manual v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). The implementation in the Core is in [description.md](description.md).

## 1. Semantics

| Instruction | `rd` |
| :--- | :--- |
| `clmul rd, rs1, rs2` | bits 31 to 0 of the carry-less product |
| `clmulh rd, rs1, rs2` | bits 63 to 32 of the carry-less product |
| `clmulr rd, rs1, rs2` | bits 62 to 31 of the carry-less product |

None of them raises an exception, and a write to `x0` is discarded. The latency of each instruction is the same for any operand value.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
