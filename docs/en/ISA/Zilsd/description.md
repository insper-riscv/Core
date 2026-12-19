# Zilsd Extension: Core Implementation

This document describes how the Core runs `ld` and `sd` on RV32. What the manual requires is in [instructions.md](instructions.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 35, "Zilsd", "Zclsd", section 35.1, version 1.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbering without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| `config_pkg` constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZILSD` | `false` | Instantiates the pair sequencer and the immediate adder; RV32 only |

## 3. Structure

| Stage | Entity | Role |
| :--- | :--- | :--- |
| ID | `zilsd_sequencer` | Replaces `ld` and `sd` with two `lw` or `sw` |
| ID | `adder` | Adds four to the immediate of the high word, which may not fit in 12 bits |

## 4. Sequence in the ID Stage

The first micro-operation accesses the word at `imm` with the even register and the second the word at `imm + 4` with the odd one. IF/ID and the PC are held between them.

| Item | Behavior |
| :--- | :--- |
| Base register | If `rs1` is the even destination of an `ld`, the high word comes first, so only the last micro-operation writes the base |
| Exception in the middle | `mepc` is the instruction address; on return it runs as a whole |
| `mtval` | Address of the word that failed |
| Interrupt and NMI | Not taken between the micro-operations |
| PMP and access faults | Each word is checked as a 4-byte access |
| `minstret` and trace | One retirement per instruction; the [RVFI record](../../pipeline/TRACE.md) joins both accesses into one of 8 bytes, and the [RHTI](../../pipeline/RHTI.md) delivers both |

## 5. Pipeline Stall

The instruction occupies the ID stage for two micro-operations, plus the memory and load dependency waits of each.

## 6. Verification

| Level | Coverage |
| :--- | :--- |
| `zilsd_sequencer` entity | Every pair with every base, micro-operation order, stalls, flush and odd registers |
| Core against Spike | `tests/priv/pairs.S`: alignments, base inside the pair, `x0`, immediates at the limit, `minstret`, faults in the middle of the pair and reserved registers |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
