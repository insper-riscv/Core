# Zbb Extension: Instructions

Chapter 29 of the manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

This document gathers what the RISC-V manual requires from the `Zbb` extension on RV32 (logic with negate, bit counting, minimum and maximum, sign extension, rotation and byte operations). The source is the unprivileged ISA manual v20260120. The implementation in the Core is in [description.md](description.md).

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
| `clz` | `0010011` | `0110000` | `00000` | `001` |
| `ctz` | `0010011` | `0110000` | `00001` | `001` |
| `cpop` | `0010011` | `0110000` | `00010` | `001` |
| `sext.b` | `0010011` | `0110000` | `00100` | `001` |
| `sext.h` | `0010011` | `0110000` | `00101` | `001` |
| `zext.h` | `0110011` | `0000100` | `00000` | `100` |
| `orc.b` | `0010011` | `0010100` | `00111` | `101` |
| `min` | `0110011` | `0000101` | `rs2` | `100` |
| `minu` | `0110011` | `0000101` | `rs2` | `101` |
| `max` | `0110011` | `0000101` | `rs2` | `110` |
| `maxu` | `0110011` | `0000101` | `rs2` | `111` |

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
| `clz` | leading zeros of $rs1$ (32 if $rs1 = 0$) |
| `ctz` | trailing zeros of $rs1$ (32 if $rs1 = 0$) |
| `cpop` | number of bits set in $rs1$ |
| `sext.b` | $rs1[7:0]$ sign extended |
| `sext.h` | $rs1[15:0]$ sign extended |
| `zext.h` | $rs1[15:0]$ zero extended |
| `orc.b` | each byte becomes `0xFF` if it has a bit set and `0x00` otherwise |
| `min` | the smaller one, signed |
| `minu` | the smaller one, unsigned |
| `max` | the larger one, signed |
| `maxu` | the larger one, unsigned |

With `ISA_ZBKB = true`, the word of `zext.h` is `pack` with `rs2 = x0` and Zbkb claims it, with the same result.

## 4. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 29 | 29.3 | Zbb: Basic bit-manipulation, Version 1.0.0 |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
