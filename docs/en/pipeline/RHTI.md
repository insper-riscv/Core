# Hart Signals for the Trace Encoder (RHTI)

This document defines what the core hands to the trace encoder over the RHTI 1.0 interface (*RISC-V Hart to Trace Encoder Interface*). E-Trace and N-Trace use the same signals.

## 1. Ports and Parameters

| Item | Rule |
| :--- | :--- |
| `o_rhti` | Instruction interface, of type `rhti_instr_t`, with at most one event per cycle |
| `o_rhti_data` | Data interface in the unified form, of type `rhti_data_t` |
| `DBG_TRACE = false` | Both ports stay at `RHTI_INSTR_NONE` and `RHTI_DATA_NONE`, with no logic or register |
| `DBG_TRACE_DATA = false` | `o_rhti_data` stays at `RHTI_DATA_NONE` |

The generic `rvfi_trace` is independent and enables only the [RVFI record](TRACE.md).

## 2. Events

An event is a retirement, an exception or an interrupt. The three come out in program order, when the instruction reaches the WB stage.

| Field | Retirement | Exception | Interrupt |
| :--- | :--- | :--- | :--- |
| `iretire` | `'1'` | `'0'` | `'0'` |
| `itype` | Instruction type (section 3) | 1 | 2 |
| `iaddr` | Address of the instruction | Address of the instruction that raised it | Address of the interrupted instruction |
| `ilastsize` | `'0'` for 16 bits and `'1'` for 32 | Size of the instruction that raised it | Size of the interrupted instruction |
| `priv` | Mode of the instruction | Mode of the instruction | Interrupted mode |
| `cause` | Zero | Trap cause | Trap cause |
| `tval` | Zero | Trap value | Zero |

`ECALL` and `EBREAK` raise the exception without retiring. A `Zcmp` instruction and a `Zilsd` or `Zclsd` pair retire once, at the last micro-operation.

Debug Mode produces no event at all: the halt does not come out as an interrupt, and the instructions handed over by the *Debug Module* show neither in the RHTI nor in the RVFI record.

## 3. Instruction Type

`itype` is 4 bits wide. A link register is `x1` or `x5`.

| Value | Instruction | Condition |
| :--- | :--- | :--- |
| 0 | Any other | |
| 3 | `MRET`, `SRET`, `MNRET` | |
| 4 and 5 | Conditional branch | Not taken and taken |
| 8 | `JALR` | Call with the target in a register |
| 9 | `JAL`, `JALR` with base `x0`, `cm.jalt` | Link destination |
| 10 | `JALR` | `rd` is `x0` and the base is not a link register |
| 11 | `JAL`, `JALR` with base `x0`, `cm.jt` | `rd` is `x0` |
| 12 | `JALR` | Co-routine swap, with both link registers and different |
| 13 | `JALR`, `cm.popret`, `cm.popretz` | Return, with a link base and `rd` not a link register |
| 14 | `JALR` | `rd` neither a link register nor `x0`, base not a link register |
| 15 | `JAL`, `JALR` with base `x0` | `rd` neither a link register nor `x0` |

## 4. Sequentially Inferable Jump

`sijump` is `'1'` when `itype` is 8, 10, 12 or 14 and the base of the jump is the destination of the `lui`, `auipc` or `c.lui` retired immediately before, with no trap between the two.

## 5. Data

| Access | `dtype` | `daddr` | `data` |
| :--- | :--- | :--- | :--- |
| Load | 0 | Effective address | Value read, at the access size |
| Store | 1 | Effective address | Value written, at the access size |
| `Zcmp`, `Zilsd` and `Zclsd` pair loads and stores | 2 and 3 | Address of each micro-operation | Value of the micro-operation |
| CSR access | 4, 5 and 6 | CSR number | Operand in the low half and value read in the high half |

The data of a load or store comes out in the cycle of the retirement. The accesses of a `Zcmp` instruction and the first access of a pair come out one by one before its retirement, with the instruction fields valid and `iretire` at `'0'`. The instruction that raises an exception does not deliver its own access.

## 6. Fields with No Source in the Core

| Field | Value |
| :--- | :--- |
| `ctx` and `ctype` | Zero, no context to report |
| `trigger` | Zero: `Sdtrig` only has the exception action and the enter Debug Mode action, not the trace ones (2, 3 and 4) |
| `trcstate` | 1 (`DEBUG`) while the hart is in Debug Mode, and 0 outside it |
| `timestamp` | The 48 low bits of the `i_mtime` port |

## 7. Verification

| Where | What it checks |
| :--- | :--- |
| Every core test but `trace_off` | `runner.py` turns on `DBG_TRACE`, the RVFI and `CHECK_RHTI`: each event against the RVFI record of the same cycle, with the type rebuilt from the encoding |
| `CoreRhtiUser` | User mode with compressed instructions |
| Per-entity tests | The classification of each instruction type |
| `CoreTraceIntegration` | The pairs, Debug Mode and both kinds of `Sdtrig` firing |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
