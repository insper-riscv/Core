# Zce Extension: Implementation in the Core

This document describes how the Core offers the `Zce` group. What the manual requires is in [instructions.md](instructions.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 28, "Zc*" Extension for Code Size Reduction, `Zce` version 1.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbering without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| Constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZCE` | `false` | No hardware of its own: declares the group, and the ISA name carries `_zce` in place of the members |

`ISA_ZCE` requires `ISA_ZCA`, `ISA_ZCB`, `ISA_ZCMP` and `ISA_ZCMT` on, and elaboration fails without any of them. In the `core` block of a platform and in profile names, `Zce` turns on the four members and `Zicsr`.

## 3. Structure

Each member brings its own hardware, described in its folder.

| Member | Constant | Implementation |
| :--- | :--- | :--- |
| `Zca` | `ISA_ZCA` | [Zca](../Zca/description.md) |
| `Zcb` | `ISA_ZCB` | [Zca](../Zca/description.md) |
| `Zcmp` | `ISA_ZCMP` | [Zca](../Zca/description.md), section 5 |
| `Zcmt` | `ISA_ZCMT` | [Zcmt](../Zcmt/description.md) |

## 4. Verification

| Level | Coverage |
| :--- | :--- |
| Core with `Zce` | The table jump tests run with the four members on |
| Members | Each has its own entity and core tests |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
