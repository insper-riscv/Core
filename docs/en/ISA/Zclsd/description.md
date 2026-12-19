# Zclsd Extension: Core Implementation

This document describes how the Core runs the 16-bit forms of `ld` and `sd`. What the manual requires is in [instructions.md](instructions.md).

## 1. Configuration

| `config_pkg` constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZCLSD` | `false` | Enables the four forms in the decompressor; requires `ISA_ZILSD` and `ISA_ZCA` |

## 2. Structure

`Zclsd` has no entity of its own. The `zc_decompressor` expands the four forms into the 32-bit `ld` and `sd`, which go through the [Zilsd](../Zilsd/description.md) sequencer.

## 3. Verification

| Level | Coverage |
| :--- | :--- |
| `zc_decompressor` entity | The 49152 16-bit words against the reference model, with the extension enabled |
| Core against Spike | `tests/priv/pairs.S`: the four forms, maximum offsets and `c.sdsp` with `x0` |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
