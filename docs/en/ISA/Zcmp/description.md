# Zcmp Extension: Implementation in the Core

This document describes how the Core executes the `Zcmp` instructions, which depends on [Zca](../Zca/description.md). What the manual requires is in [instructions.md](instructions.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 28, "Zc*", sections 28.9 (Zcmp) and 28.13 (push and pop), version 1.0.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbered without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| `config_pkg` constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZCMP` | `false` | Instantiates the sequencer; requires `ISA_ZCA` |

## 3. Structure

| Stage | Entity | Function |
| :--- | :--- | :--- |
| ID | `zcmp_sequencer` | Replaces the instruction by a sequence of 32-bit instructions |

## 4. Sequence in the ID Stage

Each instruction becomes stores or loads, `addi sp`, `addi a0` and `jalr`, one per cycle in which ID/EX accepts an instruction. IF/ID and the PC stay stopped until the last micro-operation, and a flush of IF/ID restarts the sequence.

| Item | Behaviour |
| :--- | :--- |
| `sp` | Changes only after the memories; the jump of `cm.popret` and `cm.popretz` is the last micro-operation |
| Exception in the middle | `mepc` is the address of the instruction; on return it runs whole |
| Interrupt and NMI | Not taken between micro-operations |
| `minstret` and trace | One retirement per instruction, at the last micro-operation |

## 5. Pipeline Stall

The instruction holds the ID stage for one micro-operation per cycle, plus the memory and load dependency waits of each one.

## 6. Verification

| Level | Coverage |
| :--- | :--- |
| Entity `zcmp_sequencer` | The sequence of each instruction, lists, adjustments, stalls and flush |
| Core | Programs with push, pop, returns and traps in the middle of the sequence |
| Core against Spike | `tests/priv/zcmp.S`: every list and every register pair, reserved forms, `minstret` and access faults in the middle of the sequence |
| Formal proof | `formal/zcmp_sequencer_props.sv`: each instruction becomes the micro-operations of the manual, in the exact order and number |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
