# Zcb Extension: Implementation in the Core

This document describes how the Core executes the `Zcb` instructions, which depends on [Zca](../Zca/description.md). What the manual requires is in [instructions.md](instructions.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 28, "Zc*", section 28.8 (Zcb), version 1.0.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbered without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| `config_pkg` constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZCB` | `false` | Turns on the `Zcb` forms in the decompressor; requires `ISA_ZCA` |

Some forms depend on another extension: `c.mul` requires `ISA_ZMMUL`, and `c.sext.b`, `c.zext.h` and `c.sext.h` require `ISA_ZBB`. Without it, the form is an illegal instruction.

## 3. Execution

There is no hardware of its own beyond the decompressor (`zc_decompressor`, ID stage): each form becomes the equivalent 32-bit instruction and follows its path, at the same cost in cycles.

## 4. Verification

| Level | Coverage |
| :--- | :--- |
| Entity `zc_decompressor` | Every 16-bit word against the reference model |
| Core | Program with the `Zcb` forms, in direct memory and behind the cache |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
