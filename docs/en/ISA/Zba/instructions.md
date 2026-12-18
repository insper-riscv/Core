# Zba Extension: Instructions

Chapter 29 of the manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

This document gathers what the RISC-V manual requires from the `Zba` extension on RV32 (addition with a shifted operand, used to compute array addresses). The source is the unprivileged ISA manual v20260120. The implementation in the Core is in [description.md](description.md).

## 1. Overview

The operands come from registers, or from `rs1` and an immediate in the immediate forms, and the 32-bit result goes to `rd`. No instruction raises an exception, and a write to `x0` is discarded. The latency does not depend on the operand values.

## 2. Encoding

| Instruction | `opcode` | [31:25] | [24:20] | `funct3` |
| :--- | :--- | :--- | :--- | :--- |
| `sh1add` | `0110011` | `0010000` | `rs2` | `010` |
| `sh2add` | `0110011` | `0010000` | `rs2` | `100` |
| `sh3add` | `0110011` | `0010000` | `rs2` | `110` |

## 3. Semantics

| Instruction | `rd` |
| :--- | :--- |
| `sh1add` | $(rs1 \ll 1) + rs2$ |
| `sh2add` | $(rs1 \ll 2) + rs2$ |
| `sh3add` | $(rs1 \ll 3) + rs2$ |

## 4. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 29 | 29.2 | Zba: Address generation, Version 1.0.0 |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
