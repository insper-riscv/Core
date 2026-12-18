# Zbc Extension: Instructions

Chapter 29 of the manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

This document gathers what the RISC-V manual requires from the `Zbc` extension on RV32 (the product of polynomials over GF(2), used in CRC and cryptography). The source is the unprivileged ISA manual v20260120. The implementation in the Core is in [description.md](description.md).

## 1. Overview

The operands come from registers, or from `rs1` and an immediate in the immediate forms, and the 32-bit result goes to `rd`. No instruction raises an exception, and a write to `x0` is discarded. The latency does not depend on the operand values.

## 2. Encoding

| Instruction | `opcode` | [31:25] | [24:20] | `funct3` |
| :--- | :--- | :--- | :--- | :--- |
| `clmul` | `0110011` | `0000101` | `rs2` | `001` |
| `clmulr` | `0110011` | `0000101` | `rs2` | `010` |
| `clmulh` | `0110011` | `0000101` | `rs2` | `011` |

## 3. Semantics

| Instruction | `rd` |
| :--- | :--- |
| `clmul` | bits 31 to 0 of the carry-less product |
| `clmulr` | bits 62 to 31 of the carry-less product |
| `clmulh` | bits 63 to 32 of the carry-less product |

## 4. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 29 | 29.4 | Zbc: Carry-less multiplication, Version 1.0.0 |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
