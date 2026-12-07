# Retired Instruction Trace (trace)

This document defines the record that the core exposes for each retired instruction, in the format of the RISC-V Formal Interface (RVFI), and which parts of it do not match the log of Spike. The record lets the core be compared with Spike, instruction by instruction, in simulation and without a board.

## 1. Port and Generic

The core (`core`) has the generic `has_trace` (default `false`) and the output port `o_trace`, of the type `trace_t` of the package `trace_pkg` (`src/trace/trace_pkg.vhd`).

| Item | Rule |
| :--- | :--- |
| `has_trace = false` | `o_trace` is `TRACE_NONE` (every field zero) in every cycle, the core is the same as before and the port has no logic or register |
| `has_trace = true` | `o_trace` carries one retired instruction per cycle, with `valid` at `'1'` (arrives in the next PRs of the debug front) |
| Retirement | An instruction appears once, in program order, in the cycle in which it leaves the last stage |

## 2. Record Layout

The fields follow the order and the names of RVFI. `XLEN` is 32 in this core.

| Field | Width | Meaning |
| :--- | :--- | :--- |
| `valid` | 1 | An instruction is retired in this cycle, and the other fields only hold with it at `'1'` |
| `order` | 64 | Sequence number of the instruction, from 0 on, with no gap |
| `insn` | 32 | Word of the instruction, as fetched |
| `trap` | 1 | The instruction raised a synchronous exception and wrote neither a register nor memory |
| `halt` | 1 | Always zero, because the core never halts |
| `intr` | 1 | The instruction is the first of the handler of an interrupt or an exception |
| `mode` | 2 | Privilege mode, always 3 (machine mode) |
| `ixl` | 2 | Width of `XLEN`, always 1 (32 bits) |
| `rs1_addr` | 5 | Index of the first source register, zero if the instruction does not read it |
| `rs2_addr` | 5 | Index of the second source register, zero if the instruction does not read it |
| `rs1_rdata` | `XLEN` | Value of the first source, after forwarding |
| `rs2_rdata` | `XLEN` | Value of the second source, after forwarding |
| `rd_addr` | 5 | Index of the register written, zero if the instruction writes none (including a destination of `x0`) |
| `rd_wdata` | `XLEN` | Value written to the destination, zero if `rd_addr` is zero |
| `pc_rdata` | `XLEN` | Address of the instruction |
| `pc_wdata` | `XLEN` | Address of the next instruction in execution order (the target of a taken branch, the vector of an exception or `mepc` on an `MRET`) |
| `mem_addr` | `XLEN` | Address of the word accessed, word aligned, zero with no access |
| `mem_rmask` | 4 | Bytes read of the word at `mem_addr`, one bit per byte |
| `mem_wmask` | 4 | Bytes written of the word at `mem_addr`, one bit per byte |
| `mem_rdata` | `XLEN` | Word read at `mem_addr`, valid in the bytes of `mem_rmask` |
| `mem_wdata` | `XLEN` | Word written at `mem_addr`, valid in the bytes of `mem_wmask` |

A misaligned access that crosses the word (Zicclsm) appears as a single record, with the `mem_addr` of the first word, and the mask and the data leave out the bytes of the next word; the comparator uses the byte address of Spike and `mem_addr` plus the lowest mask bit to check it.

## 3. Map to Spike (`--log-commits`)

Spike writes, for each retired instruction, the mode, the `pc`, the instruction, the register written with its value and the memory access with the byte address and, for stores, the data.

| Spike | Record field |
| :--- | :--- |
| Mode (`3`) | `mode` |
| `pc` | `pc_rdata` |
| Instruction word | `insn` |
| Register written and value (`x5 0x...`) | `rd_addr` and `rd_wdata` (Spike does not log a write to `x0`, and here `rd_addr` is zero) |
| `mem 0x<address>` on a load | `mem_addr` plus the offset given by `mem_rmask`, and `mem_rdata` |
| `mem 0x<address> 0x<data>` on a store | `mem_addr` plus the offset given by `mem_wmask`, and `mem_wdata` |
| CSR write (`c768_mstatus 0x...`) | No field, the value is checked by reading the CSR in a later instruction |
| No equivalent | `order`, `valid`, `rs1_*`, `rs2_*`, `pc_wdata`, `halt`, `ixl` and `trap` |

## 4. What Does Not Match Spike

| Difference | Reason | How the comparator treats it |
| :--- | :--- | :--- |
| `time`, `timeh` and `mtime` | Spike advances `mtime` by the time of the simulator, and the core reads the `mtime` of the platform or its own counter, so the value read differs | Ignore the value read (and the `rd_wdata` that depends on it) in `csrr` of `time` and `timeh` |
| `mcycle`, `cycle`, `mhpmcounter`, `hpmcounter` | They count cycles and events of the hardware, which Spike does not model | Ignore the value read of the cycle and event counters |
| Asynchronous interrupts (`MTIP`, `MSIP`, `MEIP`) | The interrupt arrives in a hardware cycle, and Spike does not take it at the same point of the program | Compare only programs with no asynchronous interrupt, or inject the interrupt in Spike at the same `pc` |
| Exceptions | Spike writes no line for the instruction that raises the exception (without `-l`) and shows the handler next | Treat `trap = 1` as an instruction with no line in Spike and check `pc_wdata` against the `pc` of the next line |
| Access faults (`HAS_ACCESS_FAULTS`) | The memory map of the core differs from that of Spike, which has its own | Run Spike with the same map or avoid the access outside it |
| Access address | Spike shows the byte address, and the record gives the word and the mask | Rebuild the byte address from `mem_addr` and the mask |

## 5. State of the Record

This PR only has the type, the constant `TRACE_NONE`, the generic and the port, which stays at zero. The retirement in WB, the register, memory and flow fields and `trap` and `intr` arrive in the next PRs of the debug front, without changing this layout.
