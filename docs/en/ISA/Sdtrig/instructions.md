# Sdtrig: Requirements

*RISC-V Debug Specification* 1.0, chapter ["Sdtrig"](https://docs.riscv.org/reference/debug/_attachments/riscv-debug-specification.pdf).

This document gathers what the specification defines for triggers. The implementation in the Core is in [description.md](description.md).

## 1. Overview

The extension adds no instructions. It defines triggers, configured through CSRs, that stop a hart before an instruction, a memory access or after an event.

## 2. CSRs

| CSR | Address | Contents |
| :--- | :--- | :--- |
| `tselect` | `0x7A0` | Trigger reached by the other CSRs |
| `tdata1` | `0x7A1` | Type, `dmode` and configuration |
| `tdata2` | `0x7A2` | Compared value or chosen causes |
| `tdata3` | `0x7A3` | Extra information |
| `tinfo` | `0x7A4` | Types the trigger accepts and version |
| `tcontrol` | `0x7A5` | `mte` (bit 3) and `mpte` (bit 7) |

## 3. `tdata1` types

| Type | Name |
| :--- | :--- |
| 3 | `icount` |
| 4 | `itrigger` |
| 5 | `etrigger` |
| 6 | `mcontrol6` |
| 15 | Disabled |

## 4. Actions

| Action | Effect |
| :--- | :--- |
| 0 | Breakpoint exception |
| 1 | Entry into debug mode |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
