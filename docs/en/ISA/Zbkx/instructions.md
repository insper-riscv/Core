# Zbkx Extension: Instructions

Chapter 29 of the manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

This document gathers what the RISC-V manual requires from the `Zbkx` extension on RV32 (lookups in a nibble or byte table held in a register). The source is the unprivileged ISA manual v20260120. The implementation in the Core is in [description.md](description.md).

## 1. Overview

The operands come from registers, or from `rs1` and an immediate in the immediate forms, and the 32-bit result goes to `rd`. No instruction raises an exception, and a write to `x0` is discarded. The latency does not depend on the operand values.

## 2. Encoding

| Instruction | `opcode` | [31:25] | [24:20] | `funct3` |
| :--- | :--- | :--- | :--- | :--- |
| `xperm4` | `0110011` | `0010100` | `rs2` | `010` |
| `xperm8` | `0110011` | `0010100` | `rs2` | `100` |

## 3. Semantics

| Instruction | `rd` |
| :--- | :--- |
| `xperm4` | each nibble is the nibble of $rs1$ indexed by that of $rs2$ (0 if the index exceeds 7) |
| `xperm8` | each byte is the byte of $rs1$ indexed by that of $rs2$ (0 if the index exceeds 3) |

## 4. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 29 | 29.8 | Zbkx: Crossbar permutations, Version 1.0.0 |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
