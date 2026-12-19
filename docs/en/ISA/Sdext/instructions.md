# Sdext: Requirements

*RISC-V Debug Specification* 1.0, chapter ["Sdext"](https://docs.riscv.org/reference/debug/_attachments/riscv-debug-specification.pdf).

This document gathers what the specification requires from the debug mode of a hart. The implementation in the Core is in [description.md](description.md).

## 1. Overview

Debug Mode is a mode of its own, in which the hart is halted for an external debugger. The *Debug Module* is the block that controls the hart: it asks for the halt and the resume and hands over the instructions the debugger wants to run.

## 2. Instruction

| Instruction | Word | Effect |
| :--- | :--- | :--- |
| `DRET` | `0x7B200073` | Leaves Debug Mode; outside it, it is illegal |

## 3. CSRs

The debug CSRs exist only in Debug Mode.

| CSR | Address | Content |
| :--- | :--- | :--- |
| `dcsr` | `0x7B0` | Version, halt cause, single step, `EBREAK` and privilege mode |
| `dpc` | `0x7B1` | Address of the next instruction to run |
| `dscratch0` | `0x7B2` | Free for the debugger |
| `dscratch1` | `0x7B3` | Free for the debugger |

## 4. Entry causes

From the highest to the lowest priority.

| `dcsr.cause` | Cause |
| :--- | :--- |
| 5 | Halt requested for right after reset |
| 3 | Halt request |
| 1 | `EBREAK` with the bit of the current mode set in `dcsr` |
| 4 | Single step |

`dpc` holds the address of the `EBREAK` on cause 1 and that of the next instruction on the others.

## 5. Operation in Debug Mode

1. Interrupts, including the non-maskable one, are masked.
2. An exception does not jump to the handler and does not change `mepc`, `mcause` and `mtval`.
3. Instructions run with machine privilege, and `WFI` is a `NOP`.
4. Branches, jumps and `AUIPC` may be treated as illegal.

## 6. Single step

With `dcsr.step`, the resume runs one instruction and the hart returns to Debug Mode. If the instruction traps, the halt happens with the PC already at the handler, before it runs.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
