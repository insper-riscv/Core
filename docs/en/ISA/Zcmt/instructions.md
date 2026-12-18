# Zcmt Extension: Instructions

Chapter 28 of the manual (["Zc*" Extension for Code Size Reduction](https://docs.riscv.org/reference/isa/v20260120/unpriv/zc.html)).

This document gathers what the RISC-V manual requires of the `Zcmt` extension (table jump). The source is the unprivileged ISA manual v20260120, sections 28.10 and 28.14. `Zcmt` requires `Zca` and `Zicsr`. The implementation in the Core is in [description.md](description.md).

## 1. Overview

The program keeps the addresses of often called functions in a table of 256 words in instruction memory. A 16-bit instruction picks an entry of the table and jumps to it, in place of `j`, `jal` or the `auipc` and `jalr` pair. The `jvt` CSR holds the address of the table.

## 2. Encoding

| Instruction | Bits [15:10] | Bits [9:2] | Bits [1:0] | Condition |
| :--- | :--- | :--- | :--- | :--- |
| `cm.jt index` | `101000` | `index` | `10` | `index` < 32 |
| `cm.jalt index` | `101000` | `index` | `10` | `index` >= 32 |

The space is that of `c.fsdsp`, so `Zcmt` cannot coexist with `Zcd`.

## 3. The jvt CSR

| Item | Value |
| :--- | :--- |
| Address | `0x017` |
| Access | Read and write, in U mode too |
| Bits [XLEN-1:6] | `base`, WARL: the address of the table, always a multiple of 64 |
| Bits [5:0] | `mode`, WARL: `000000` is the jump table mode, the others are reserved |

## 4. Semantics

The address of the entry is the base plus the index times the word size.

116722
\text{entry} = \text{jvt.base} + 4 \cdot \text{index}
116722

The instruction reads the word at that address and jumps to it with bit 0 cleared. `cm.jalt` also writes `pc + 2` to `ra`.

### 4.1. Fetch of the Entry

| Rule of the manual | Consequence |
| :--- | :--- |
| The entry is an extension of the instruction itself | The execution takes two instruction fetches, and both need execute permission. Read permission is irrelevant |
| Writes to the table | The fetch only sees them after a `fence.i` |
| Exception on either fetch | `mepc` is the address of the jump instruction, `mcause` that of the kind of fault and `mtval` the address of the fetch that failed |
| Byte order | That of data, which in the Core is `little-endian` like the instruction fetch |

## 5. References

| Chapter | Section | Title |
| :--- | :--- | :--- |
| 28 | 28.10 | Zcmt |
| 28 | 28.14 | Table Jump Overview |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
