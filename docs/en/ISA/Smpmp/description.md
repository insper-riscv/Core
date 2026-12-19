# Smpmp: implementation in the Core

This document describes the physical memory protection of the Core. The number of entries is the `PRIV_PMP_ENTRIES` constant of the `config_pkg`, which is 0 (default), 16 or 64 and requires `ISA_ZICSR` when not zero. [Smepmp](../Smepmp/description.md) adds `mseccfg`, with which M mode is subject to the entries too.

## 1. Reference

| Item | Value |
| :--- | :--- |
| Volume and section | II, section 3.7, Physical Memory Protection |
| Source | RISC-V manual, privileged architecture, version 20260120 |
| Manual requirements | [instructions.md](instructions.md) |

## 2. CSRs

| CSR | Addresses | Behaviour |
| :--- | :--- | :--- |
| `pmpcfg0` to `pmpcfg15` | `0x3A0` to `0x3AF` | One byte per entry, bits 6 and 5 zero and `W` only with `R` |
| `pmpaddr0` to `pmpaddr63` | `0x3B0` to `0x3EF` | Address bits 33 to 2, with a 4-byte granularity |

Entries above `PRIV_PMP_ENTRIES` read zero and ignore writes. An entry with `L` set ignores writes until reset, and a locked `TOR` also locks the previous `pmpaddr`.

## 3. Access rules

The lowest numbered matching entry decides. Machine mode passes an entry without `L` and an address no entry matches, and user mode needs the `R`, `W` or `X` bit of the matching entry. A failure raises the access-fault exceptions.

| Access | Cause | `mtval` |
| :--- | :--- | :--- |
| Instruction fetch | 1 | PC of the instruction, or the address of the second word when only it is refused |
| Load | 5 | address of the refused word |
| Store | 7 | address of the refused word |

A misaligned access that crosses words is checked word by word. If the first passes and the second does not, the first part of a store has already been written, which the manual allows.

## 4. Where the check happens

| Path | Stage | Cost |
| :--- | :--- | :--- |
| Fetch | ID, over the PC registered in `IF/ID`, with the result carried to EX | no cycle |
| Data | MEM, over the registered address | one cycle per access, and two for an access that crosses words |

The extra data cycle only exists when the access can be refused, that is, in user mode (or with `MPRV`) or with some locked entry enabled. An instruction that writes a PMP CSR holds the instruction in ID until the write takes effect, so the next fetch is already checked against the new values. The IF stage takes no part.

## 5. Limits

1. The fetch is checked after it is read from memory, so a jump into a refused region still reads the address.
2. A 32-bit instruction at an address that is a multiple of 2 and not of 4 takes two words, and `pmp_fetch` checks both with a second checker, which costs area when `ISA_ZCA` is on.

## 6. Verification

The `make test-priv` target compares with Spike the matching, priority, lock, `MPRV` and word-crossing rules. The proofs `formal/pmp_check_props.sv`, `formal/pmp_bank_props.sv` and `formal/fetch_guard_props.sv` cover the access decision, the locks and the two word fetch.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
