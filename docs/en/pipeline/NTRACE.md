# Trace Encoder (N-Trace)

This document defines what the trace encoder delivers with `DBG_TRACE_FORMAT = NTRACE`, in N-Trace 1.0 (*RISC-V N-Trace*). The entity, ports, registers, queue and filters are those of the [E-Trace](ETRACE.md) encoder.

## 1. Modes

| `trTeInstMode` | Mode | Conditional branches |
| :--- | :--- | :--- |
| 3 | `BTM` | One message per taken branch |
| 6 | `HTM` | One bit per branch in the history |

## 2. Messages

| `TCODE` | Message | When it comes out |
| :--- | :--- | :--- |
| 9 | `ProgTraceSync` | Start of the trace and return after a loss |
| 3 and 4 | `DirectBranch` and `IndirectBranch` | Taken branch in `BTM`; register jump and trap |
| 28 | `IndirectBranchHist` | Register jump and trap in `HTM` |
| 11, 12 and 29 | `Sync` versions | The first branch message after the synchronization interval expires |
| 27 | `ResourceFull` | Full history or instruction counter, and repeated history |
| 30 | `RepeatBranch` | Identical branch messages in a row |
| 33 | `ProgTraceCorrelation` | End of the trace |
| 8 | `Error` | A message that did not fit in the queue |
| 2 | `Ownership` | Privilege, with `trTeContext` on |

## 3. Optimizations

| Bit of `trTeInstFeatures` | Optimization |
| :--- | :--- |
| 2 | Sequentially inferable jump |
| 3 | Implicit return, with the stack of `DBG_TRACE_RETURN_STACK` up to 32 levels |
| 8 | Repeated history |
| 9 | All direct jumps recorded |
| 10 | High address bits cut by sign |

## 4. Verification

`CoreNTrace` compares the path decoded by `riscv-tools` with the RVFI in `BTM` and `HTM`, with each optimization, traps and interrupts. `CoreNTraceCounter` and `CoreNTracePartial` repeat the loops with the other two kinds of implicit return, the second one with the 32 level stack. `CoreNTraceUser` covers user mode with compressed instructions, and `CoreNTraceFeatures` the loss, the restart and the address range filter. The same test reads the `TCODE` of each message straight from the bytes and requires every one in the standard to come out and be decoded.

Without stalling the hart, a message that does not fit in the queue is lost. The `Error` message comes out when there is room, and the trace restarts with a `ProgTraceSync` from the instruction that arrives after it.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
