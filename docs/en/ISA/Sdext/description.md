# Sdext: implementation in the Core

This document describes the debug mode of the Core. The extension is turned on by the constant `ISA_SDEXT` of the `config_pkg` (default `false`) and requires `ISA_ZICSR`. Turned off, it generates no logic, the debug inputs are ignored and the outputs stay at `0`.

## 1. Reference

| Item | Value |
| :--- | :--- |
| Specification | *RISC-V Debug Specification* 1.0, chapter "Sdext" |
| Requirements | [instructions.md](instructions.md) |

## 2. Execution model

While halted, the hart fetches no instructions. The *Debug Module* hands over one 32-bit word at a time, and the core runs it in the pipeline as a machine mode instruction. The resume restarts the fetch at `dpc`. There is no debug ROM and no memory region of the *Debug Module*.

## 3. Interface with the Debug Module

All the ports belong to the `core` top and are in the clock domain of the core.

| Port | Direction | Behavior |
| :--- | :--- | :--- |
| `i_dbg_haltreq` | input | Level. With the hart running, the next instruction that reaches EX is aborted and the hart halts |
| `i_dbg_resumereq` | input | Level. With the hart halted and no instruction in flight, the hart resumes at `dpc` |
| `i_dbg_resethaltreq` | input | The hart halts before the first instruction after reset |
| `i_dbg_ackhavereset` | input | Clears `o_dbg_havereset` |
| `o_dbg_halted` | output | The hart is in Debug Mode |
| `o_dbg_running` | output | The hart is running |
| `o_dbg_resumeack` | output | One cycle pulse on the resume; the *Debug Module* lowers `i_dbg_resumereq` when it sees it |
| `o_dbg_havereset` | output | Rises on reset and stays until acknowledged |
| `i_dbg_instr_valid`, `i_dbg_instr` | input | Instruction offered to the halted hart |
| `o_dbg_instr_ready` | output | The transfer happens in the cycle where `valid` and `ready` are `1` |
| `o_dbg_instr_done` | output | Pulse when the accepted instruction ends |
| `o_dbg_instr_err` | output | With `done`: the instruction ended in an exception |
| `i_dbg_data` | input | Value of `data0`, read through the CSR `0x7B4` |
| `o_dbg_data`, `o_dbg_data_we` | output | Value and write pulse of the CSR `0x7B4` |

The CSR `0x7B4` is in the range reserved to Debug Mode and is the shadow of `data0` (`hartinfo.dataaccess` equal to 0, with `dataaddr` equal to `0x7B4` and two `dscratch` registers).

| Access | Instructions the *Debug Module* hands over |
| :--- | :--- |
| Read `xN` | `csrw 0x7B4, xN` |
| Write `xN` | `csrr xN, 0x7B4` |
| Read or write a CSR | Saves a register in `dscratch0`, does the operation through it and restores it |
| Read or write memory | Loads and stores with the address in a register |

## 4. Instructions in Debug Mode

| Instruction | Behavior |
| :--- | :--- |
| `EBREAK` | Ends without error and without entering the pipeline; marks the end of a sequence |
| `DRET` | Ends without entering the pipeline and resumes the hart |
| Branches, jumps, `AUIPC`, `MRET`, `MNRET` and 16-bit encodings | Illegal: end with an error |
| `ECALL` and any exception | End with an error, without changing trap CSRs |
| `WFI` | `NOP` |
| `FENCE.I` | As in machine mode, with the flush of the data cache and the invalidation of the instruction cache |

The instructions of Debug Mode do not show in `o_retire`, in `o_trap_take`, in the RVFI record or in the [RHTI](../../pipeline/RHTI.md), which only reports `trcstate` equal to `DEBUG`.

## 5. CSRs

| CSR | Address | Behavior |
| :--- | :--- | :--- |
| `dcsr` | `0x7B0` | `debugver` 4; `ebreakm` (15), `ebreaku` (12, with `ISA_U`), `step` (2) and `prv` (1:0) writable; `cause` (8:6) and `nmip` (3) read-only; `mprven` (4) at 1; `stepie`, `stopcount` and `stoptime` at 0 |
| `dpc` | `0x7B1` | Bit 0 at zero and bit 1 writable only with `ISA_ZCA` |
| `dscratch0`, `dscratch1` | `0x7B2`, `0x7B3` | Read and write |
| `data0` | `0x7B4` | Shadow of the register of the *Debug Module* |

## 6. Rules

1. The halt aborts the instruction in EX through the same path as an interrupt: it has no effect and runs again on the resume. A halt request waits for a `FENCE.I` or a `Zcmp` instruction to end; the single step and the halt on reset stop before the instruction starts.
2. Entering Debug Mode does not change `mstatus`, `mepc`, `mcause` or `mtval`. With U mode, the hart goes to M, `dcsr.prv` keeps the previous mode and the resume returns to `prv`, with `MPRV` cleared when the target is U.
3. With `dcsr.step`, interrupts are masked until the instruction ends.
4. `mcycle`, `time` and the event counters keep running in Debug Mode, and `minstret` counts the instructions handed over by the *Debug Module*.

## 7. Verification

| Target | What it checks |
| :--- | :--- |
| Entity tests | Mode control, CSR bank and instruction filter |
| Core tests | Halt at several cycles, including during multiplication, division and external wait, single step, `EBREAK`, halt on reset, exceptions in Debug Mode, held interrupt and a U mode program |
| Formal proofs | `formal/debug_ctrl_props.sv`, `formal/csr_debug_bank_props.sv` and `formal/debug_instr_filter_props.sv` |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
