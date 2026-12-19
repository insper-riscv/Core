# Zicntr in the Core

This document describes how the Core implements the base counters `cycle`, `time` and `instret`, the machine CSRs `mcycle` and `minstret` that they mirror, and the 64-bit counter block that Zihpm also uses. What the manual requires is in [instructions.md](instructions.md), the performance counters are in [Zihpm](../Zihpm/description.md), and the CSR file that hosts them (read, atomic write, illegality) is in [Zicsr](../Zicsr/description.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 6, Zicntr and Zihpm Extensions for Counters, version 2.0 (section 6.1.1, Zicntr) |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbered without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| Parameter | Where it is defined | Default | Effect |
| :--- | :--- | :--- | :--- |
| `ISA_ZICNTR` | `config_pkg` constant | `false` | Adds `time` and the read-only mirrors `cycle` and `instret`; requires `ISA_ZICSR` |
| `tick_cycles` | `core` generic | 50 | Clock cycles per `time` tick (50 gives 1 MHz at 50 MHz) |
| `time_external` | `core` generic | `false` | `time` mirrors the `mtime` of the `i_mtime` port (the CLINT) in place of the own counter |

Elaboration fails if `ISA_ZICNTR` is on without `ISA_ZICSR`. Zicntr is independent of Zihpm.

## 3. 64-bit counter block

Every counter is an instance of `counter64`, which keeps the value in two halves. With the default width of 64 bits, each half has 32 bits. Zihpm instantiates the same block with a width $W$ from 1 to 64 bits, where the low half keeps the $\min(W,32)$ low bits and the high half the remaining $W-32$ (absent when $W \le 32$).

| Aspect | Behavior |
| :--- | :--- |
| Increment | The low half adds 1 in the cycles with increment enabled |
| Carry | When the low half was at $2^{32}-1$, the carry is registered and the high half adds 1 in the next cycle, with no 64-bit adder in the combinational path |
| Read | The high half read already includes the pending carry, so the pair read is always the ideal 64-bit value |
| Write to the low half | Replaces the value and cancels the increment and the carry of the same cycle |
| Write to the high half | Replaces the value and drops the pending carry |
| Width | The bits of each output above the width of the half read zero, and a write keeps only the bits that fit; the carry leaves the low half when all its bits are one |
| Reset | Clears both halves and the carry |

A write wins over the increment of its own cycle, in each half.

## 4. Zicntr counters

### 4.1. Addresses and rules

There are 3 counters of 64 bits. The Core does not implement `mcounteren`, and access to that address is illegal. The Core has only M-mode, and the privileged manual says that in harts without U-mode the `mcounteren` register should not exist ([section 2.1.1.11](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html#mcounteren)).

| Counter | Low half | High half | Read-only mirror (low and high) | Increments | Write |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `mcycle` | `0xB00` | `0xB80` | `cycle` at `0xC00` and `0xC80` | Every clock cycle, including stall cycles, unless inhibited | Yes, in each half |
| `minstret` | `0xB02` | `0xB82` | `instret` at `0xC02` and `0xC82` | On every retired instruction, one cycle after the retirement, unless inhibited or canceled | Yes, in each half |
| `time` | `0xC01` | `0xC81` | Only the read form exists | On every divider tick, never inhibited | No |

Addresses `0xB01` and `0xB81` do not exist, and `time` has no machine form. An effective write to `cycle`, `instret` or `time` is an illegal access (`mcause = 2`). Without `ISA_ZICNTR` only `mcycle` and `minstret` exist.

### 4.2. Instruction retirement

The instruction in EX retires when it is valid, the pipeline advances and there is no exception. The retire pulse stays pending until the MEM stage advances (one cycle, with no stalls), so that a load or store exception taken in MEM cancels it, and the failing access does not count in `minstret`.

| Situation | Effect on `minstret` |
| :--- | :--- |
| Pending retirement | A read of `minstret` and `instret` already adds the pending retirement, and the actual addition happens when the MEM stage advances |
| MEM exception while the retirement is pending | The retirement is canceled and does not count |
| Write to `minstret` in the same cycle | The retirement of the writing instruction itself is dropped |
| Instruction that raises an exception in EX | Produces no retire pulse |

### 4.3. Tick divider and `time`

`time` adds 1 on every pulse of the tick divider. The divider counts from 0 to $tick\_cycles - 1$, emits the pulse in the cycle where the count reaches the end and returns to 0 in the next cycle. Reset clears the count.

$$f_{time} = \frac{f_{clock}}{tick\_cycles}$$

Without `time_external`, `time` derives from the Core's own clock, and the resolution is set by `tick_cycles` (at least 1). With `time_external = true` (the platform has a CLINT) `time` and `timeh` are the read-only shadow of the 64-bit `mtime` that the platform delivers on the `i_mtime` port, as section 3.2.1 of the privileged volume demands: the own counter and the tick divider are not instantiated, and `time` follows a write to `mtime` and the `mtime` period of the CLINT (`mtime_hz` of `platform.yaml`).

## 5. `mcountinhibit`

The `mcountinhibit` register sits at `0x320` and exists in every profile with `ISA_ZICSR`. The bits of the table below accept writes, the event counter bits are in [Zihpm](../Zihpm/description.md), and the other bits read zero and ignore writes.

| Bit | Inhibits |
| :--- | :--- |
| 0 | `mcycle` |
| 1 | Nothing (`time` cannot be inhibited) |
| 2 | `minstret` |

An inhibited counter keeps its value and stays readable and writable. Inhibiting `minstret` also suspends the sum of the pending retirement that the read shows.

## 6. Profile without `ISA_ZICNTR`

The privileged specification requires `mcycle` and `minstret` in M-mode, counting in 64 bits, with or without Zicntr ([section 2.1.1.10](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html#2-1-1-10-hardware-performance-monitor)). Without the extension, what changes is the unprivileged part.

| CSR | Without `ISA_ZICNTR` |
| :--- | :--- |
| `mcycle`, `minstret` and the high halves | Count and accept writes |
| `mcountinhibit` | Bits 0 and 2 writable |
| `cycle`, `time`, `instret` and the high halves | Nonexistent, and access is illegal (`mcause = 2`) |

## 7. Formal verification

| Proof | File | What it guarantees |
| :--- | :--- | :--- |
| `counter64` | `formal/counter64_props.sv` of the Common-Components | The pair of halves is always the ideal 64-bit value, a write wins over the increment, the carry is never lost and the value does not decrease without a write (induction, cover) |
| `csr_file` with and without Zicntr | `formal/csr_cntr_props.sv` | Event counters fixed at zero without Zihpm, illegal mirrors without Zicntr, values read from `mcycle`, `minstret` and mirrors, write per half, read-only mirrors and `time`, bits 0 and 2 of `mcountinhibit` and retirement cancellation (6-cycle BMC, cover) |

The proof procedure is in [FORMAL.md](../../formal/FORMAL.md).

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
