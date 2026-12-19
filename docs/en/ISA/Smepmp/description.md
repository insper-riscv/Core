# Smepmp Extension: Core Implementation

This document describes how the Core implements `Smepmp` on top of [Smpmp](../Smpmp/description.md). What the manual requires is in [instructions.md](instructions.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 6, "Smepmp", version 1.0 |
| Source | Volume II of the RISC-V manual (privileged architecture) |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| `config_pkg` constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_SMEPMP` | `false` | Enables `mseccfg` and the `MML` table; requires `PRIV_PMP_ENTRIES` above zero |

## 3. Structure

| Stage | Entity | Role |
| :--- | :--- | :--- |
| EX | `csr_mseccfg_bank` | Holds `MML`, `MMWP` and `RLB`; instantiated by `csr_pmp_bank` |
| EX | `csr_pmp_bank` | Applies `RLB` to the locks, accepts `RW = 01` with `MML` and refuses the locked rules with execution |
| ID and MEM | `pmp_check` and `pmp_mml` | Check each access with `MML` and `MMWP` |

With `MML` or `MMWP` set, the data accesses of M mode are checked, which adds one cycle to each. A write to `mseccfg` holds the next instruction in ID, so its fetch is already checked with the new value.

## 4. Verification

| Level | Coverage |
| :--- | :--- |
| `pmp_mml` entity | The 256 `pmpcfg` fields in both modes and the three accesses |
| `pmp_check` entity | Random entries, addresses and `mseccfg` against a model of the manual |
| Bank entities | Sticky bits, `RLB`, refused writes and `RW = 01` |
| Formal | `pmp_check` against the table of the manual and the locks of the bank (`formal/pmp_smepmp_*_props.sv`) |
| Core against Spike | `tests/priv/smepmp.S`: the 16 `LRWX` values in M and U for load, store and fetch, write rules and `MMWP` |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
