# Zba: Instructions

This document gathers what the RISC-V manual requires from the `Zba` extension on RV32. The source is the bit manipulation chapter of the [unprivileged manual v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). The implementation in the Core is in [description.md](description.md).

## 1. Semantics

| Instruction | `rd` |
| :--- | :--- |
| `sh1add rd, rs1, rs2` | $rd = (rs1 \ll 1) + rs2$ |
| `sh2add rd, rs1, rs2` | $rd = (rs1 \ll 2) + rs2$ |
| `sh3add rd, rs1, rs2` | $rd = (rs1 \ll 3) + rs2$ |

None of them raises an exception, and a write to `x0` is discarded. The latency of each instruction is the same for any operand value.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
