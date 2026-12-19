# Trace Encoder (E-Trace)

This document defines the trace encoder of the core, which turns the [RHTI](RHTI.md) into E-Trace 2.1 packets (*Efficient Trace for RISC-V*) and is controlled through the *Trace Control Interface* 1.0.

## 1. Connection

The entity `trace_encoder` is instantiated by the SoC next to the core when `DBG_TRACE` is on.

| Port | Connection |
| :--- | :--- |
| `i_rhti` | `o_rhti` of the core |
| `o_stall` | `i_trace_stall` of the core |
| `i_address`, `i_write`, `i_data_in`, `o_data_out` | 32-bit register bus with a word address and combinational read |
| `o_stream`, `i_ready` | Trace sink, over `trace_stream_t` |

Each packet comes out in the envelope of the *Unformatted Trace & Diagnostic Data Packet Encapsulation* 1.0: one byte with the payload length, the one-byte `srcID` when `trTeInstSrcBits` is not zero, and the payload with its repeated high bytes removed.

## 2. Registers

| Address | Register | Content |
| :--- | :--- | :--- |
| `0x000` | `trTeControl` | `Active`, `Enable`, `InstTracing`, `Empty`, `InstMode` (6), triggers, overflow, hart stall, `InhibitSrc` and periodic synchronization |
| `0x004` | `trTeImpl` | Encoder component, interface 1.0 and E-Trace 2.1 |
| `0x008` | `trTeInstFeatures` | Optional modes of section 3, `SrcID` and `SrcBits` (0 or 8) |
| `0x00C` and `0x01C` | `trTeInstFilters` and `trTeDataFilters` | Applies filter 0 |
| `0x040` to `0x04C` | `trTs` | Timestamp, with `DBG_TRACE_TIME_BITS` other than 0 |
| `0x400` to `0x408` | Filter 0 | Privilege, cause, trap type and the comparators |
| `0x600` and `0x620` | Comparators 0 and 1 | Address or `tval` range, with match modes 0, 1 and 2 and the address request |

With `trTeActive` at zero the component is held in reset. The modes only change with instruction tracing off.

## 3. Modes

| Bit of `trTeInstFeatures` | Mode | Hardware |
| :--- | :--- | :--- |
| 0 | Always full address | Always |
| 1 | Implicit exception | Always |
| 2 | Sequentially inferable jump | Always |
| 3 | Implicit return, with `irets` | `DBG_TRACE_RETURN_MODE` other than `NONE` |
| 4 | Branch predictor | `DBG_TRACE_BPRED_BITS` other than 0 |
| 5 | Jump target cache | `DBG_TRACE_JTC_BITS` other than 0 |

In the `PARTIAL` mode the stack keeps the 16 low bits of the return address. In the `COUNTER` mode it keeps no address at all, and every return with a count other than zero is inferred, which assumes a well behaved program.

## 4. Start, End and Loss

1. When tracing is turned on the support packet comes out, and the first instruction is reported in a start format 3.
2. When it is turned off, the last qualified instruction is reported, and a support packet ends the trace.
3. With `trTeInstStallEna` the encoder stalls the hart before the queue fills up.
4. Without the stall, a packet that does not fit is lost. A support packet reports the loss, and the trace restarts with a synchronization.

The format 3 packets carry the timestamp with `DBG_TRACE_TIME_BITS` and the context with `DBG_TRACE_CONTEXT_BITS`. The core has no context source, so the field is zero.

## 5. Decoding

`riscv-tools trace decode` rebuilds the path from the ELF. Without `Zca`, the option `address-lsb=2` gives the alignment, and implicit exception needs `trap-vector`.

## 6. Data

With `DBG_TRACE_DATA`, the port `i_rhti_data` receives `o_rhti_data`, and `trTeDataControl` turns data tracing on, leaves out values or addresses, and chooses a full address or a difference from the last access of the same size.

| Access | Packet `format` | Content |
| :--- | :--- | :--- |
| Load and store | 0 | Size, full value and address |
| `Zcmp` load and store | 1 | Same as load and store |
| CSR | 2 | Number, value read and operand |

The envelope gains the one-bit `type` field, 0 for instructions and 1 for data, which the decoder receives as `type-bits=1`. The two streams are merged packet by packet, with the instruction stream first. An access that does not fit in the queue is lost. Once the data queue drains, a support packet with `dloss` reports the loss, and the following addresses and values go in full again. With `trTeDataStallEna` the encoder stalls the hart before that happens.

## 7. Verification

| Where | What it checks |
| :--- | :--- |
| `CoreETrace`, `CoreETraceCounter`, `CoreETracePartial` | The decoded path against the RVFI in every mode, with traps, interrupts and a slow sink, in the three kinds of implicit return |
| `CoreETraceUser` | The path in user mode with compressed instructions |
| `CoreETraceFeatures` | Loss and resynchronization, the address range filter, time and context |
| `CoreETraceData`, `CoreETraceDataZcmp` | Address, size and value of each access, the `Zcmp` ones included, the address only, value only and data only options, and the reported data loss |
| Per-entity tests | Stack, predictor, cache, envelope, queue, filter and registers |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
