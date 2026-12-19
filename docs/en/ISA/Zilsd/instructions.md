# Zilsd Extension: Instructions

Chapter 35 of the manual (["Zilsd", "Zclsd" Extensions for Load/Store pair for RV32](https://docs.riscv.org/reference/isa/v20260120/unpriv/zilsd.html)), section 35.1.

This document gathers what the RISC-V manual requires of the `Zilsd` extension, which only exists on RV32. The Core implementation is in [description.md](description.md).

## 1. Overview

`ld` and `sd` move 64 bits between memory and a register pair, using the encodings RV64 gives them.

## 2. Encoding

| Instruction | Opcode | `funct3` | Operation |
| :--- | :--- | :--- | :--- |
| `ld rd, imm(rs1)` | `LOAD` | `011` | Loads `rd` with bits 31 to 0 and `rd+1` with bits 63 to 32 |
| `sd rs2, imm(rs1)` | `STORE` | `011` | Stores `rs2` and `rs2+1` in the same order |

## 3. Rules

| Rule | Requirement |
| :--- | :--- |
| Pair register | Even number; odd ones are reserved |
| `ld` with `rd` = `x0` | Both words are discarded and `x1` is not written |
| `sd` with `rs2` = `x0` | Both words are zero and `x1` is not read |
| Decomposition | The access may become two 4-byte accesses, in any order and interruptible |
| Exception in an `ld` | The base register keeps its original value; the other register of the pair may have changed |
| Alignment | Natural only for addresses that are multiples of 8; the others follow the misaligned access rules |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
