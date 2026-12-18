# Zbs: Instructions

This document gathers what the RISC-V manual requires from the `Zbs` extension on RV32. The source is the bit manipulation chapter of the [unprivileged manual v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). The implementation in the Core is in [description.md](description.md).

## 1. Semantics

| Instruction | `rd` |
| :--- | :--- |
| `bclr rd, rs1, rs2` | $rs1$ with the indexed bit cleared |
| `bclri rd, rs1, shamt` | $rs1$ with the indexed bit cleared |
| `bext rd, rs1, rs2` | the indexed bit of $rs1$, 0 or 1 |
| `bexti rd, rs1, shamt` | the indexed bit of $rs1$, 0 or 1 |
| `binv rd, rs1, rs2` | $rs1$ with the indexed bit inverted |
| `binvi rd, rs1, shamt` | $rs1$ with the indexed bit inverted |
| `bset rd, rs1, rs2` | $rs1$ with the indexed bit set |
| `bseti rd, rs1, shamt` | $rs1$ with the indexed bit set |

None of them raises an exception, and a write to `x0` is discarded. The latency of each instruction is the same for any operand value.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
