# Zbkx: Instructions

This document gathers what the RISC-V manual requires from the `Zbkx` extension on RV32. The source is the bit manipulation chapter of the [unprivileged manual v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). The implementation in the Core is in [description.md](description.md).

## 1. Semantics

| Instruction | `rd` |
| :--- | :--- |
| `xperm4 rd, rs1, rs2` | each nibble is the nibble of $rs1$ indexed by the one of $rs2$ (0 if the index exceeds 7) |
| `xperm8 rd, rs1, rs2` | each byte is the byte of $rs1$ indexed by the one of $rs2$ (0 if the index exceeds 3) |

None of them raises an exception, and a write to `x0` is discarded. The latency of each instruction is the same for any operand value.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
