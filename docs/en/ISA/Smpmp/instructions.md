# Smpmp: Requirements

Privileged manual, section 3.7 ([Physical Memory Protection](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html#pmp)).

This document gathers what the RISC-V manual requires from physical memory protection. The implementation in the Core is in [description.md](description.md).

## 1. Overview

Each entry has a configuration byte in a `pmpcfg` and an address in a `pmpaddr`, holding bits 33 to 2 of the physical address on RV32. There are up to 64 entries. There are no new instructions: everything goes through the CSR instructions.

## 2. Configuration Byte

| Bits | Field | Meaning |
| :--- | :--- | :--- |
| 7 | `L` | Locks the entry until reset and applies the rule to machine mode too |
| 6:5 | 0 | Reserved |
| 4:3 | `A` | `OFF` (0), `TOR` (1), `NA4` (2) or `NAPOT` (3) |
| 2 | `X` | Fetch allowed |
| 1 | `W` | Write allowed; reserved without `R` |
| 0 | `R` | Read allowed |

## 3. Matching and Priority

`TOR` matches the addresses from the `pmpaddr` of the previous entry (zero for entry 0) up to before its own. `NAPOT` encodes the region size in the trailing ones of `pmpaddr`. The lowest numbered entry that matches any byte of the access decides, and the access fails if it does not cover all bytes. With no matching entry, machine mode passes and the others fail, when at least one entry is implemented.

## 4. Faults

A refused fetch raises cause 1, a load cause 5 and a store cause 7. An instruction or access split in parts may be checked part by part, and `mtval` gets the address of the part that failed.

## 5. References

| Volume | Section | Title |
| :--- | :--- | :--- |
| II | 3.7.1 | Physical Memory Protection CSRs |
| II | 3.7 | Physical Memory Protection |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
