# Zcmt Extension: Implementation in the Core

This document describes how the Core executes `cm.jt` and `cm.jalt` and holds the `jvt` CSR. What the manual requires is in [instructions.md](instructions.md), and the boot fragment in [boot.md](boot.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 28, "Zc*" Extension for Code Size Reduction, `Zcmt` version 1.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbering without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| Constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZCMT` | `false` | Instantiates the sequencer in the ID stage, the `jvt` CSR and the table read on the instruction port |

`ISA_ZCMT` requires `ISA_ZCA` and `ISA_ZICSR`, and elaboration fails without them. With the default, none of the three blocks exists and the core is the same as before.

## 3. Structure

| Step | Entity | Role |
| :--- | :--- | :--- |
| ID | `zcmt_sequencer` | Recognizes the instruction, asks for the table entry and replaces it with a `jalr` |
| IF | `stage_if` | Reads the address of the entry on the instruction port in place of the fetch |
| EX | `csr_jvt_bank` | Holds `jvt`, inside the CSR file |
| EX | `stage_ex` | Raises the fetch fault of the entry |

## 4. Decoding in the ID Stage

The table is in instruction memory, which the data port may not be able to read. So the entry is read on the instruction port, with the instruction held in ID, and only then does the jump enter the EX stage.

| Cycle | Step | Action |
| :--- | :--- | :--- |
| 0 | Address | Adds `jvt.base` and the index times 4, and registers the sum |
| 1 | Presentation | The address goes to the instruction memory and is checked as a fetch |
| 2 | Capture | The word read is registered; a cache miss stretches this step |
| 3 | Jump | ID delivers `jalr rd, 0(x0)` with the word read in place of `rs1` |

During the first three cycles the PC and IF/ID are held and ID/EX gets a bubble. The sequence only starts with no older CSR instruction in the EX stage, since it may be writing `jvt`, and a flush of IF/ID restarts it.

### 4.1. Disabled Instructions

Without `ISA_ZCMT`, the encoding is reserved in the decompressor and raises an illegal instruction, and address `0x017` is a CSR that does not exist.

## 5. Execution in the EX Stage

The jump is an ordinary `jalr`: it clears bit 0 of the target, writes `pc + 2` to `rd` (`ra` in `cm.jalt`, `x0` in `cm.jt`) and redirects the PC like any jump. The instruction retires once, and the trace record holds the 16-bit instruction, the target read from the table as the next PC and a zero `rs1`.

### 5.1. Exceptions and Interrupts

| Situation | Behavior |
| :--- | :--- |
| Entry in a non executable region, with `PRIV_ACCESS_FAULTS`, or denied by the PMP | The memory is not read; cause 1, `mepc` on the jump instruction, `mtval` on the address of the entry and `ra` untouched |
| Entry beyond `ADDR_BITS`, without `PRIV_ACCESS_FAULTS` | The entry read is zero, as in an instruction fetch |
| Interrupt during the read | Stays pending until the `jalr` reaches EX; `mepc` is that of the jump instruction, which runs again |

### 5.2. PMP Check

The fetch of the entry is an instruction fetch and needs the same check: execute permission in the current privilege mode (`MPRV` has no effect), over the whole word at the address `o_tbl_addr` of the ID stage, while `o_tbl_fetch` asks for the read. The denial enters at `i_tbl_denied` in the same cycle, the sequencer does not read the memory and EX raises cause 1. In `core`, with `PRIV_PMP_ENTRIES` above zero, an instance of `pmp_check` checks `tbl_addr` and drives `tbl_denied`; without a PMP the signal is zero.

## 6. Pipeline Stall

| Case | Stall cycles in ID |
| :--- | :---: |
| Entry answered in the same cycle | 3 |
| Instruction cache miss on the entry | 3 plus those of the miss |
| Older CSR instruction in EX | 1 or 2 more |

The jump itself costs the same as a `jalr`.

## 7. Software and Linker

The Core only executes the instruction. The program or the linker builds the table.

| Item | Requirement |
| :--- | :--- |
| Alignment | 64 bytes, that of the low bits of `jvt` |
| Size | Up to 256 words: `cm.jt` uses the first 32 and `cm.jalt` the others |
| Placement | Executable memory. In a `picolibc` image, a `.text.jvt` section lands in instruction memory with no change to the linker script |
| Symbol | The psABI names the base of the table `__jvt_base$` and the section the linker creates on table jump relaxation `.riscv.jvt` |
| `jvt` | The program writes it before the first jump, with `la t0, __jvt_base$` and `csrw jvt, t0` |
| Tasks | `jvt` is context state: an operating system saves and restores it when tasks use different tables |

The GNU Binutils 2.47 `ld` assembles `cm.jt` and `cm.jalt` written in the program but does not do the relaxation that generates them from ordinary calls.

## 8. Formal Verification

The properties in `formal/zcmt_sequencer_props.sv` check the sequencer by BMC and cover, with three mutants (see [FORMAL.md](../../formal/FORMAL.md)). The port only reads the table entry while the stage waits, never a denied address, the `jalr` carries the `rd` of the index and leaves with the word the memory answered, or with the address of the entry on a fault.

In the core, `tests/priv/zcmt.S` compares with Spike `jvt`, the jumps with and without link, the U mode access and the table fetch fault.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
