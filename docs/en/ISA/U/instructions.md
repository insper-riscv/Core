# User Mode: Requirements

Privileged manual ([Machine-Level ISA](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html)).

This document gathers what the RISC-V manual requires from a core with machine and user modes and no supervisor. The source is the privileged manual v20260120. The implementation in the Core is in [description.md](description.md).

## 1. Overview

User mode is the least privileged level (code `00`). The `U` bit of `misa` announces it. An exception or interrupt goes to machine mode, and `MRET` returns to the mode saved in `mstatus.MPP`.

## 2. Privileged Instructions

| Instruction | [31:20] | `rs1` | `funct3` | `rd` | `opcode` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `ECALL` | `0x000` | `x0` | `000` | `x0` | `1110011` |
| `MRET` | `0x302` | `x0` | `000` | `x0` | `1110011` |
| `WFI` | `0x105` | `x0` | `000` | `x0` | `1110011` |

In user mode `MRET` is illegal, `WFI` is illegal when `mstatus.TW` is 1 and `ECALL` raises cause 8.

## 3. State

| Field or CSR | Requirement |
| :--- | :--- |
| `mstatus.MPP` | Holds the previous mode; only accepts existing modes |
| `mstatus.MPRV` | Machine mode loads and stores use the privilege of `MPP`; an `MRET` to user mode clears it |
| `mstatus.TW` | Makes `WFI` illegal outside machine mode |
| `mcounteren` | Allows each counter for user mode |
| `menvcfg`, `menvcfgh` | Exist when there is user mode |

## 4. References

| Volume | Section | Title |
| :--- | :--- | :--- |
| II | 3.1.6 | Machine Status Registers |
| II | 3.1.11 | `mcounteren` |
| II | 3.1.18 | `menvcfg` |
| II | 3.3 | Machine-Mode Privileged Instructions |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
