# Retired Instruction Trace (trace)

This document defines the record that the core exposes for each retired instruction, in the format of the RISC-V Formal Interface (RVFI), the file that the testbench writes from it and which parts of it do not match the log of Spike. The record lets the core be compared with Spike, instruction by instruction, in simulation and without a board.

## 1. Port and Generic

The core (`core`) has the generic `has_trace` (default `false`) and the output port `o_trace`, of the type `trace_t` of the package `trace_pkg` (`src/trace/trace_pkg.vhd`).

| Item | Rule |
| :--- | :--- |
| `has_trace = false` | `o_trace` is `TRACE_NONE` (every field zero) in every cycle, the core is the same as before and the port has no logic or register |
| `has_trace = true` | `o_trace` carries one instruction per cycle, retired with `valid` at `'1'` or excepted with `trap` at `'1'` (arrives in the next PRs of the debug front) |
| Retirement | `valid` at `'1'` matches the `o_retire` pulse, once per instruction, in program order |
| Exception | The instruction that raises a synchronous exception comes out with `trap` at `'1'` and `valid` at `'0'`, on an output separate from `o_retire`, and only `insn` and `pc_rdata` hold |
| `order` counter | It does not exist in the hardware: the testbench numbers the lines of the file of section 3 |

## 2. Record Layout

The fields follow the order and the names of RVFI, without `order`, and the order of the table is the order of the `record` and of the columns of the file. `XLEN` is 32 in this core, and the Hex column gives the hexadecimal digits of the column of the file.

| # | Field | Width | Hex | Meaning |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `valid` | 1 | 1 | An instruction is retired in this cycle, the same as `o_retire`, and the other fields only hold with it at `'1'` |
| 2 | `insn` | 32 | 8 | Word of the instruction, as fetched |
| 3 | `trap` | 1 | 1 | The instruction raised a synchronous exception and wrote neither a register nor memory, and comes out with `valid` at `'0'` |
| 4 | `halt` | 1 | 1 | Always zero, because the core never halts |
| 5 | `intr` | 1 | 1 | The instruction is the first of the handler of an interrupt or an exception |
| 6 | `mode` | 2 | 1 | Privilege mode, always 3 (machine mode) |
| 7 | `ixl` | 2 | 1 | Width of `XLEN`, always 1 (32 bits) |
| 8 | `rs1_addr` | 5 | 2 | Index of the first source register, zero if the instruction does not read it |
| 9 | `rs2_addr` | 5 | 2 | Index of the second source register, zero if the instruction does not read it |
| 10 | `rs1_rdata` | `XLEN` | 8 | Value of the first source, after forwarding |
| 11 | `rs2_rdata` | `XLEN` | 8 | Value of the second source, after forwarding |
| 12 | `rd_addr` | 5 | 2 | Index of the register written, zero if the instruction writes none (including a destination of `x0`) |
| 13 | `rd_wdata` | `XLEN` | 8 | Value written to the destination, zero if `rd_addr` is zero |
| 14 | `pc_rdata` | `XLEN` | 8 | Address of the instruction |
| 15 | `pc_wdata` | `XLEN` | 8 | Address of the next instruction in execution order (the target of a taken branch, the vector of an exception or `mepc` on an `MRET`) |
| 16 | `mem_addr` | `XLEN` | 8 | Effective address of the access, in bytes and unaligned, zero with no access |
| 17 | `mem_rmask` | 4 | 1 | Bytes read of the word that contains `mem_addr`, one bit per byte |
| 18 | `mem_wmask` | 4 | 1 | Bytes written of the word that contains `mem_addr`, one bit per byte |
| 19 | `mem_rdata` | `XLEN` | 8 | Word read that contains `mem_addr`, valid in the bytes of `mem_rmask` |
| 20 | `mem_wdata` | `XLEN` | 8 | Word written that contains `mem_addr`, valid in the bytes of `mem_wmask` |

The converter of the comparator derives the size and the value of the access from the masks: the size is the number of bits at `'1'` in the mask, and the value is that of the word shifted by the lowest bit of the mask. A misaligned access that crosses the word (Zicclsm) appears as a single record, with the `mem_addr` of the first byte, and the mask and the data cover only the first word; the PR that records memory fixes how the bytes of the next word enter.

## 3. Testbench File

The cocotb testbench writes the record to a text file, and the writer arrives in PR 4 of the debug front (this PR only fixes the contract).

| Item | Rule |
| :--- | :--- |
| Lines | One per cycle with `valid` or `trap` at `'1'`, in the order they come out |
| Columns | Separated by one space, the first is `order` and the other 20 are the fields of section 2, in the order of the table |
| `order` | Line counter of the testbench, from 0 on, in 16 hexadecimal digits |
| Numbers | Lowercase hexadecimal, no `0x` prefix, padded with leading zeros to the digits of the Hex column of section 2 |
| Example | `0000000000000000 1 00500093 0 0 0 3 1 00 00 00000000 00000000 01 00000005 00000000 00000004 00000000 0 0 00000000 00000000` |

## 4. Map to Spike (`--log-commits`)

Spike writes, for each retired instruction, the mode, the `pc`, the instruction, the register written with its value and the memory access with the byte address and, for stores, the data.

| Spike | Record field |
| :--- | :--- |
| Mode (`3`) | `mode` |
| `pc` | `pc_rdata` |
| Instruction word | `insn` |
| Register written and value (`x5 0x...`) | `rd_addr` and `rd_wdata` (Spike does not log a write to `x0`, and here `rd_addr` is zero) |
| `mem 0x<address>` on a load | `mem_addr`, the size from `mem_rmask` and the value in `mem_rdata` |
| `mem 0x<address> 0x<data>` on a store | `mem_addr`, the size from `mem_wmask` and the value in `mem_wdata` |
| CSR write (`c768_mstatus 0x...`) | No field, the value is checked by reading the CSR in a later instruction |
| No equivalent | `valid`, `rs1_*`, `rs2_*`, `pc_wdata`, `halt`, `ixl` and `trap` |

## 5. What Does Not Match Spike

| Difference | Reason | How the comparator treats it |
| :--- | :--- | :--- |
| `time`, `timeh` and `mtime` | Spike advances `mtime` by the time of the simulator, and the core reads the `mtime` of the platform or its own counter, so the value read differs | Ignore the value read (and the `rd_wdata` that depends on it) in `csrr` of `time` and `timeh` |
| `mcycle`, `cycle`, `mhpmcounter`, `hpmcounter` | They count cycles and events of the hardware, which Spike does not model | Ignore the value read of the cycle and event counters |
| Asynchronous interrupts (`MTIP`, `MSIP`, `MEIP`) | The interrupt arrives in a hardware cycle, and Spike does not take it at the same point of the program | Compare only programs with no asynchronous interrupt, or inject the interrupt in Spike at the same `pc` |
| Exceptions | Spike writes no line for the instruction that raises the exception (without `-l`) and shows the handler next | Treat `trap = 1` as an instruction with no line in Spike and check `pc_wdata` against the `pc` of the next line |
| Access faults (`HAS_ACCESS_FAULTS`) | The memory map of the core differs from that of Spike, which has its own | Run Spike with the same map or avoid the access outside it |

## 6. Data Path to WB

With `has_trace` at `true`, the core instantiates the entity `trace_pipe` (`src/trace/trace_pipe.vhd`), which carries the data of each instruction alongside the pipeline, from ID to WB. It has one stage per barrier register (ID/EX, EX/MEM and MEM/WB) and uses the enable of each one, so the data on the output is that of the instruction the MEM/WB register holds. The validity does not go through the entity, and it is the pipeline's own (`memwb_valid`). With `has_trace` at `false` the entity does not exist and the core is the same as before.

| Data | Source | Stage where it enters |
| :--- | :--- | :--- |
| `insn` | Output of the IF/ID register | ID/EX |
| `pc_rdata` | `pc` of the instruction, output of the IF/ID register | ID/EX |
| `rs1_addr`, `rs2_addr` | Indices that the ID stage extracts from the instruction | ID/EX |
| `rs1_rdata`, `rs2_rdata` | Values after forwarding, the operands the instruction uses in EX | EX/MEM |
| `pc_next` | Target of the taken branch or jump, or `pc + 4` | EX/MEM |
| `mem_addr` | Effective address, the sum of the ALU adder, in bytes and unaligned | EX/MEM |
| `mem_wdata`, `mem_wmask` | Aligned data and byte mask of the store | EX/MEM |

The type `trace_wb_t` of `trace_pkg` gathers this data, and it does not yet form the record of section 2: the fields that depend on the instruction (zeroing a source register it does not read, `rd_wdata`, the load masks, the vector of an exception and the `mepc` of an `MRET` in `pc_wdata`) arrive with the record.

## 7. State of the Record

The `o_trace` port stays at zero. The type, the constant `TRACE_NONE`, the generic, the port and the data path to WB exist. The retirement in WB, the register, memory and flow fields, `trap`, `intr` and the writer of the file arrive in the next PRs of the debug front, without changing the layout of section 2.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
