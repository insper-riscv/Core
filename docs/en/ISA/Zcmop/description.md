# Zcmop Extension: Implementation in the Core

This document describes how the Core executes the `Zcmop` instructions, which depends on [Zca](../Zca/description.md). What the manual requires is in [instructions.md](instructions.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 9, "Zimop", section 9.1 (Zcmop), version 1.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbered without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| `config_pkg` constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZCMOP` | `false` | Turns on `c.mop.n` in the decompressor; requires `ISA_ZCA` |

## 3. Execution

The decompressor (`zc_decompressor`, ID stage) turns `c.mop.n` into `addi x0, x0, 0`: it writes no register or memory, raises no exception and takes one cycle. Without `ISA_ZCMOP`, the encoding is an illegal instruction.

## 4. Verification

| Level | Coverage |
| :--- | :--- |
| Entity `zc_decompressor` | The eight encodings and the reserved neighbours against the reference model |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
