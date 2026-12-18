# Zca Extension: Implementation in the Core

This document describes how the Core fetches and executes the 16-bit instructions of `Zca`. What the manual requires is in [instructions.md](instructions.md). The extensions that depend on it have their own documents: [Zcb](../Zcb/description.md), [Zcmop](../Zcmop/description.md) and [Zcmp](../Zcmp/description.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 28, "Zc*" Extension for Code Size Reduction, section 28.5 (Zca), version 1.0.0; forms of chapter 27 ("C"), version 2.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbered without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| `config_pkg` constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZCA` | `false` | Aligner in the fetch stage, decompressor in the ID stage, PC steps of 2 and the `C` bit of `misa` |

With neither `F` nor `D` in the Core, `Zca` holds the whole `C` extension, so the `C` bit of `misa` follows it. With `ISA_ZCA = false`, neither the aligner nor the decompressor exists in the elaboration and the core is the same as before.

## 3. Structure

| Stage | Entity | Function |
| :--- | :--- | :--- |
| IF | `fetch_aligner` | Builds the instruction from the word read and a stored half word |
| ID | `zc_decompressor` | Turns the 16-bit instruction into the equivalent 32-bit one |
| EX | `fetch_access` | Joins the permissions of the two words of a split instruction |

## 4. Fetch in the IF Stage

The instruction memories still deliver aligned 32-bit words.

| `pc[1]` | Stored half word | Instruction | Word read |
| :--- | :--- | :--- | :--- |
| 0 | not used | starts in the word read | the one of `pc` |
| 1 | valid, 16 bits | the stored one | none is needed |
| 1 | valid, 32 bits | stored half plus the low half of the word read | the next one |
| 1 | invalid | incomplete: bubble, and the high half is stored | the one of `pc` |

Sequential code loses no cycle. Only a jump to an address multiple of 2 and not of 4 costs one extra cycle, short or long the instruction, so that the decision to stop the PC does not depend on the word read. Every PC redirection drops the half word, including `FENCE.I` and the replay of an instruction cache miss. A split instruction may cross two cache lines, and each half is an ordinary fetch.

## 5. Decoding in the ID Stage

The decompressor turns the instruction into the 32-bit one before the master decoder. A reserved encoding, or one of an extension that is off, becomes a word that no decoder claims, and the core raises an illegal instruction exception.

## 6. Branches and Exceptions

| Item | Behaviour |
| :--- | :--- |
| Branch and jump target | Multiple of 2; cause 0 does not exist |
| `mepc` and `mnepc` | Bit 1 is writable |
| Link of `jal` and `jalr` | `pc + 2` for a 16-bit instruction |
| Access fault on a split instruction | Cause 1, if either word is not executable or is refused by the PMP, with `mtval` at the address of the first part that failed |

## 7. Trace

The `insn` field of the RVFI record holds the instruction as fetched, the 16-bit one zero extended. The instruction class used to fill the register and memory fields comes from the equivalent instruction.

## 8. Verification

| Level | Coverage |
| :--- | :--- |
| Entity `zc_decompressor` | All 49152 16-bit words against a reference model written from the manual |
| Entity `fetch_aligner` | Random stream of 16 and 32-bit instructions with jumps, memory misses and stalls |
| Formal proof `fetch_aligner_props.sv` | The delivered instruction is the one in memory at the PC, by induction |
| Formal proof `fetch_guard_props.sv` | Both words of a split instruction pass the PMP and the map |
| Core | Split instructions, links, 2-byte targets and exceptions, in direct memory and behind the cache |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
