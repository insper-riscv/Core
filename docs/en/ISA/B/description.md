# B Extension: Implementation in the Core

`B` is the name of the set [Zba](../Zba/description.md), [Zbb](../Zbb/description.md) and [Zbs](../Zbs/description.md). It adds no instruction and no hardware. What the manual requires is in [instructions.md](instructions.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 29, Bit Manipulation Extensions, section 29.1 (B), version 1.0.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbered without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| `config_pkg` constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_B` | `false` | Declares `B`; the elaboration requires `ISA_ZBA`, `ISA_ZBB` and `ISA_ZBS` |
| `ISA_ZBA`, `ISA_ZBB`, `ISA_ZBS` | `false` | Instantiate the decoders and the units |

In a platform, `riscv-tools` turns the three on when the profile asks for `B`.

## 3. What software sees

With the three extensions on, the derived constant `CAP_B` is `true`, the B bit (bit 1) of `misa` reads 1, and the profile name and the `-march` carry the letter `B` in place of `_zba_zbb_zbs`.

## 4. Verification

Verification is that of the three extensions. The profile matrix builds `B` as a group, and the `misa` tests check the bit.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
