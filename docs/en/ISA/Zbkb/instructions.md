# Zbkb Extension: Instructions

Chapter 29 of the manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

This document gathers what the RISC-V manual requires from the `Zbkb` extension on RV32 (logic with negate, rotation, packing and permutations of bits and bytes). The source is the unprivileged ISA manual v20260120. The implementation in the Core is in [description.md](description.md).

## 1. Overview

The operands come from registers, or from `rs1` and an immediate in the immediate forms, and the 32-bit result goes to `rd`. No instruction raises an exception, and a write to `x0` is discarded. The latency does not depend on the operand values.

## 2. Encoding

| Instruction | `opcode` | [31:25] | [24:20] | `funct3` |
| :--- | :--- | :--- | :--- | :--- |
| `andn` | `0110011` | `0100000` | `rs2` | `111` |
| `orn` | `0110011` | `0100000` | `rs2` | `110` |
| `xnor` | `0110011` | `0100000` | `rs2` | `100` |
| `rol` | `0110011` | `0110000` | `rs2` | `001` |
| `ror` | `0110011` | `0110000` | `rs2` | `101` |
| `rori` | `0010011` | `0110000` | `shamt` | `101` |
| `rev8` | `0010011` | `0110100` | `11000` | `101` |
| `brev8` | `0010011` | `0110100` | `00111` | `101` |
| `pack` | `0110011` | `0000100` | `rs2` | `100` |
| `packh` | `0110011` | `0000100` | `rs2` | `111` |
| `zip` | `0010011` | `0000100` | `01111` | `001` |
| `unzip` | `0010011` | `0000100` | `01111` | `101` |

## 3. Semantics

| Instruction | `rd` |
| :--- | :--- |
| `andn` | $rs1 \land \lnot rs2$ |
| `orn` | $rs1 \lor \lnot rs2$ |
| `xnor` | $\lnot(rs1 \oplus rs2)$ |
| `rol` | $rs1$ rotated left by $rs2[4:0]$ |
| `ror` | $rs1$ rotated right by $rs2[4:0]$ |
| `rori` | $rs1$ rotated right by `shamt` |
| `rev8` | the bytes of $rs1$ in reverse order |
| `brev8` | the bits of each byte of $rs1$ in reverse order |
| `pack` | $rs2[15:0]$ in the high half and $rs1[15:0]$ in the low half |
| `packh` | $rs2[7:0]$ in byte 1 and $rs1[7:0]$ in byte 0 |
| `zip` | interleaves the bits of the low and high halves of $rs1$ |
| `unzip` | gathers the even bits in the low half and the odd bits in the high half |

## 4. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 29 | 29.6 | Zbkb: Bit-manipulation for Cryptography, Version 1.0.0 |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
