# Zca, Zcb and Zcmop: Implementation in the Core

This document describes how the Core fetches and executes 16-bit instructions. What the manual requires is in [instructions.md](instructions.md).

## 1. Configuration

| Constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZCA` | `false` | Aligner in the fetch stage, decompressor in the ID stage, PC steps of 2 and the `C` bit of `misa` |
| `ISA_ZCB` | `false` | `Zcb` forms in the decompressor |
| `ISA_ZCMOP` | `false` | `c.mop.n` in the decompressor |
| `ISA_ZCMP` | `false` | Sequencer of `cm.push`, `cm.pop`, `cm.popret`, `cm.popretz`, `cm.mva01s` and `cm.mvsa01` |

With `ISA_ZCA = false`, neither the aligner nor the decompressor exists in the elaboration and the core is the same as before.

## 2. Fetch

The instruction memories still deliver aligned 32-bit words. The aligner builds the instruction from the word read and from a half word register.

| `pc[1]` | Stored half word | Instruction | Word read |
| :--- | :--- | :--- | :--- |
| 0 | not used | starts in the word read | the one of `pc` |
| 1 | valid, 16 bits | the stored one | none is needed |
| 1 | valid, 32 bits | stored half plus the low half of the word read | the next one |
| 1 | invalid | incomplete: bubble, and the high half is stored | the one of `pc` |

Sequential code loses no cycle. Only a jump to an address multiple of 2 and not of 4 costs one extra cycle, short or long the instruction, so that the decision to stop the PC does not depend on the word read. Every PC redirection drops the half word, including `FENCE.I` and the replay of an instruction cache miss.

A split instruction may cross two lines of the instruction cache. Each half is an ordinary fetch, and the replay goes back to the instruction address.

## 3. Decoding

The decompressor turns the 16-bit instruction into the 32-bit one before the master decoder, in the ID stage. A reserved encoding becomes a word that no decoder claims, and the core raises an illegal instruction exception.

## 4. Branches and Exceptions

| Item | Behaviour |
| :--- | :--- |
| Branch and jump target | Multiple of 2; cause 0 does not exist |
| `mepc` | Bit 1 is writable |
| Link of `jal` and `jalr` | `pc + 2` for a 16-bit instruction |
| Instruction access fault on a split instruction | Cause 1, with `mtval` at the address of the half that failed |

## 4.1. Zcmp

With `ISA_ZCMP`, the ID stage replaces each Zcmp instruction by a sequence of 32-bit instructions (stores or loads, `addi sp`, `addi a0` and `jalr`), one per cycle in which ID/EX accepts an instruction. IF/ID and the PC stay stopped until the last micro-operation, and a flush of IF/ID restarts the sequence.

| Item | Behaviour |
| :--- | :--- |
| `sp` | Changes only after the memories; the jump of `cm.popret` and `cm.popretz` is the last micro-operation |
| Exception in the middle | `mepc` is the address of the instruction; on return it runs whole |
| Interrupt | Not taken between micro-operations |
| `minstret` and trace | One retirement per instruction, at the last micro-operation |

## 5. Trace

The `insn` field of the RVFI record holds the instruction as fetched, the 16-bit one zero extended. The instruction class used to fill the register and memory fields comes from the equivalent instruction.

## 6. Verification

| Level | Coverage |
| :--- | :--- |
| Entity `zc_decompressor` | All 49152 16-bit words against a reference model written from the manual |
| Entity `fetch_aligner` | Random stream of 16 and 32-bit instructions with jumps, memory misses and stalls |
| Core | Program with split instructions, links, 2-byte targets, `Zcb` forms and exceptions, in direct memory and behind the cache |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
