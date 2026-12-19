# Smepmp Extension: Requirements

Chapter 6 of volume II of the manual (["Smepmp" Extension for PMP Enhancements](https://docs.riscv.org/reference/isa/v20260120/priv/smepmp.html)).

This document gathers what the RISC-V manual requires of the `Smepmp` extension, which depends on [Smpmp](../Smpmp/instructions.md). The Core implementation is in [description.md](description.md).

## 1. Overview

`Smepmp` subjects M mode to the PMP and allows regions that only U mode reaches.

## 2. `mseccfg` CSR

`mseccfg` (`0x747`) and, on RV32, `mseccfgh` (`0x757`).

| Bit | Name | Rule |
| :--- | :--- | :--- |
| 0 | `MML` | Changes the meaning of `L` and of `RW = 01`; once set, only reset clears it |
| 1 | `MMWP` | M mode becomes denied where no entry matches; once set, only reset clears it |
| 2 | `RLB` | Locked entries may be written; with `RLB` at 0 and any entry with `L = 1`, it cannot be set again |

## 3. Permissions with `MML`

| `L R W X` | M mode | U mode |
| :--- | :--- | :--- |
| 0 0 0 0 | none | none |
| 0 0 0 1 | none | X |
| 0 0 1 0 | RW | R |
| 0 0 1 1 | RW | RW |
| 0 1 0 0 | none | R |
| 0 1 0 1 | none | RX |
| 0 1 1 0 | none | RW |
| 0 1 1 1 | none | RWX |
| 1 0 0 0 | none | none |
| 1 0 0 1 | X | none |
| 1 0 1 0 | X | X |
| 1 0 1 1 | RX | X |
| 1 1 0 0 | R | none |
| 1 1 0 1 | RX | none |
| 1 1 1 0 | RW | none |
| 1 1 1 1 | R | R |

## 4. Writes with `MML`

Without `RLB`, a `pmpcfg` write of a locked rule with execution (`LRWX` equal to `1001`, `1010`, `1011` or `1101`) is ignored. M mode does not execute where no entry matches.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
