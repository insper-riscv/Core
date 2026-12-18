# Smrnmi: Requirements

Privileged manual, chapter 8 (["Smrnmi" Extension](https://docs.riscv.org/reference/isa/v20260120/priv/smrnmi.html)).

This document gathers what the RISC-V manual requires from the resumable non-maskable interrupt. The implementation in the Core is in [description.md](description.md).

## 1. Overview

An ordinary NMI overwrites `mepc` and `mcause` and does not allow a return. `Smrnmi` gives the NMI its own CSRs and the `MNRET` instruction, and the `NMIE` bit keeps another NMI from erasing the state before it is saved.

## 2. Instruction

| Instruction | [31:20] | `rs1` | `funct3` | `rd` | `opcode` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `MNRET` | `0x702` | `x0` | `000` | `x0` | `1110011` |

`MNRET` exists only in machine mode: it returns to `mnepc`, in the mode of `mnstatus.MNPP`, and sets `NMIE`.

## 3. CSRs

| CSR | Address | Contents |
| :--- | :--- | :--- |
| `mnscratch` | `0x740` | Free for the handler |
| `mnepc` | `0x741` | PC of the interrupted instruction |
| `mncause` | `0x742` | Cause of the NMI, with the interrupt bit |
| `mnstatus` | `0x744` | `NMIE` (bit 3) and `MNPP` (bits 12 and 11) |

## 4. Operation

`NMIE` resets to zero and, while it is zero, interrupts stay masked. Software can only set it. The handler addresses are defined by the platform.

## 5. References

| Volume | Section | Title |
| :--- | :--- | :--- |
| II | 8.1 | RNMI Interrupt Signals |
| II | 8.2 | RNMI Handler Addresses |
| II | 8.3 | RNMI CSRs |
| II | 8.4 | MNRET Instruction |
| II | 8.5 | RNMI Operation |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
