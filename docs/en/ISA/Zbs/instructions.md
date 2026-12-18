# Zbs Extension: Instructions

Chapter 29 of the manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

This document gathers what the RISC-V manual requires from the `Zbs` extension on RV32 (clear, extract, invert and set one bit). The source is the unprivileged ISA manual v20260120. The implementation in the Core is in [description.md](description.md).

## 1. Overview

The operands come from registers, or from `rs1` and an immediate in the immediate forms, and the 32-bit result goes to `rd`. No instruction raises an exception, and a write to `x0` is discarded. The latency does not depend on the operand values.

## 2. Encoding

| Instruction | `opcode` | [31:25] | [24:20] | `funct3` |
| :--- | :--- | :--- | :--- | :--- |
| `bclr` | `0110011` | `0100100` | `rs2` | `001` |
| `bclri` | `0010011` | `0100100` | `shamt` | `001` |
| `bext` | `0110011` | `0100100` | `rs2` | `101` |
| `bexti` | `0010011` | `0100100` | `shamt` | `101` |
| `binv` | `0110011` | `0110100` | `rs2` | `001` |
| `binvi` | `0010011` | `0110100` | `shamt` | `001` |
| `bset` | `0110011` | `0010100` | `rs2` | `001` |
| `bseti` | `0010011` | `0010100` | `shamt` | `001` |

## 3. Semantics

| Instruction | `rd` |
| :--- | :--- |
| `bclr` | $rs1$ with the bit at the position cleared |
| `bclri` | like `bclr`, position in the immediate |
| `bext` | the bit of $rs1$ at the position, 0 or 1 |
| `bexti` | like `bext`, position in the immediate |
| `binv` | $rs1$ with the bit at the position inverted |
| `binvi` | like `binv`, position in the immediate |
| `bset` | $rs1$ with the bit at the position set |
| `bseti` | like `bset`, position in the immediate |

## 4. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 29 | 29.5 | Zbs: Single-bit instructions, Version 1.0.0 |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
