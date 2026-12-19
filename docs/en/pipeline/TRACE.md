# Retired Instruction Trace (trace)

This document defines the record that the core exposes for each retired instruction, in the format of the RISC-V Formal Interface (RVFI), the file that the testbench writes from it and which parts of it do not match the log of Spike. The record lets the core be compared with Spike, instruction by instruction, in simulation and without a board.

## 1. Port and Generic

The core (`core`) has the generic `rvfi_trace` (default `false`) and the output port `o_trace`, of the type `trace_t` of the package `trace_pkg` (`src/trace/trace_pkg.vhd`).

| Item | Rule |
| :--- | :--- |
| `rvfi_trace = false` | `o_trace` is `TRACE_NONE` (every field zero) in every cycle, the port generates no logic or register |
| `rvfi_trace = true` | `o_trace` carries at most one instruction per cycle, the one in WB, retired with `valid` at `'1'` or excepted with `trap` at `'1'` |
| Retirement | `valid` at `'1'` in the first cycle of the instruction in WB, once per instruction and in program order, a few cycles after its `o_retire` pulse. `o_retire` pulses in EX and therefore also counts the instruction that later raises an exception in MEM, which comes out with `trap` |
| Exception | The instruction that raises a synchronous exception comes out with `trap` at `'1'` and `valid` at `'0'`, and only `insn`, `pc_rdata`, `pc_wdata`, `intr`, `mode` and `ixl` hold. The interrupted instruction does not appear in the record, because it is executed again |
| `order` counter | It does not exist in the hardware: the testbench numbers the lines of the file of section 3 |

## 2. Record Layout

The fields follow the order and the names of RVFI, without `order`, and the order of the table is the order of the `record` and of the columns of the file. `XLEN` is 32 in this core, and the Hex column gives the hexadecimal digits of the column of the file.

| # | Field | Width | Hex | Meaning |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `valid` | 1 | 1 | An instruction is retired in this cycle. Without it and without `trap`, every field is zero |
| 2 | `insn` | 32 | 8 | Word of the instruction, as fetched |
| 3 | `trap` | 1 | 1 | The instruction raised a synchronous exception and wrote neither a register nor memory, and comes out with `valid` at `'0'` |
| 4 | `halt` | 1 | 1 | Always zero, because the core never halts |
| 5 | `intr` | 1 | 1 | The instruction is the first of the handler of an interrupt or an exception (only with Zicsr, which provides the handler) |
| 6 | `mode` | 2 | 1 | Privilege mode, 3 in machine mode and 0 in user mode |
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
| 17 | `mem_rmask` | 4 | 1 | Bytes read, one bit per byte (section 2.1) |
| 18 | `mem_wmask` | 4 | 1 | Bytes written, one bit per byte (section 2.1) |
| 19 | `mem_rdata` | `XLEN` | 8 | Data read, valid in the bytes of `mem_rmask` and zero in the others |
| 20 | `mem_wdata` | `XLEN` | 8 | Data written, valid in the bytes of `mem_wmask` |

With `ISA_ZILSD`, `rs2_rdata`, `rd_wdata`, `mem_rdata` and `mem_wdata` are 64 bits wide (16 digits) and `mem_rmask` and `mem_wmask` are 8 bits wide (2 digits). An `ld` or `sd` comes out in a single record: `mem_addr` is the lower of the two addresses, the mask is `0xff`, the value of the odd register is in the high half, and `rd_addr` (or `rs2_addr`) is the even register. Without the extension the widths are those of the table.

### 2.1. Mask and Data of the Access

| Access | Bit 0 of the mask | Data |
| :--- | :--- | :--- |
| Fits in one word, aligned or not | Byte of lowest address of the word that contains `mem_addr` | The word, with each byte in its position |
| Crosses the word boundary (Zicclsm) | Byte of `mem_addr` | The value accessed, from bit 0 |

In both cases the converter of the comparator derives the size and the value of the access the same way: the size is the number of bits at `'1'` in the mask, and the value is that of the data shifted by the lowest bit of the mask. The access that crosses the word comes out as a single record, with the mask `0x3` or `0xf`, and the data of a crossing store comes from the value of `rs2`.

### 2.2. Interrupt and Exception in the Sequence

| Event | What the record shows |
| :--- | :--- |
| Exception | One record with `trap`, with the vector in `pc_wdata`, followed by the first record of the handler with `intr`. Without Zicsr there is no handler, and `pc_wdata` holds the address that follows the instruction |
| Interrupt | No record of the interrupted instruction. The first record of the handler has `intr`, and the `pc_wdata` of the previous record is the return address (`mepc`), different from the `pc_rdata` of the handler |

## 3. Testbench File

The cocotb testbench writes the record to a text file, with the writer of `tests/python/utils/rvfi.py`.

| Item | Rule |
| :--- | :--- |
| Lines | One per cycle with `valid` or `trap` at `'1'`, in the order they come out |
| Columns | Separated by one space, the first is `order` and the other 20 are the fields of section 2, in the order of the table |
| `order` | Line counter of the testbench, from 0 on, in 16 hexadecimal digits |
| Numbers | Lowercase hexadecimal, no `0x` prefix, padded with leading zeros to the digits of the Hex column of section 2 |
| Example | `0000000000000000 1 00500093 0 0 0 3 1 00 00 00000000 00000000 01 00000005 00000000 00000004 00000000 0 0 00000000 00000000` |

### 3.1. How to Record

The writer watches the `o_trace` port while the program runs and writes the file at the end. The core needs `rvfi_trace` at `true` (parameter of the entry in `tests/python/tests.json`).

```python
recorder = TraceRecorder(dut)
await run_program(dut, program, boot_fetch=True, drain=DRAIN_CYCLES)
write_trace(Path("hw.trace"), recorder.stop())
```

The `boot_fetch` option delivers the instruction of address 0 during the reset, without which the file starts with the exception of a zero word. The `drain` option lets the instructions that are in the pipeline at the end of the program reach the file.

### 3.2. How to Compare with Spike

1. Build the program into an ELF that runs on both sides, at an address that Spike accepts as memory (the addresses below `0x1000` are its own).
2. Run the ELF on Spike, with the memory map of the core, recording the commit log.
3. Run the same binary in the testbench and write the file, starting at the entry address of the ELF.
4. Compare the two.

```bash
spike --isa=rv32im_zicsr_zicclsm -m0x2000:0x6000,0x8000:0x8000 --pc=0x2000 \
  -l --log=spike.log --log-commits program.elf
riscv-tools trace-compare --spike-log spike.log --hw-trace hw.trace --hw-format rvfi
```

Spike first runs an initialization stretch of its own from `0x1000`, and the comparator does not drop it; before comparing, remove from the log the lines before the first one of the entry address.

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
| `time`, `timeh` and `mtime` | Spike advances `mtime` by the time of the simulator, and the core reads the `mtime` of the platform or its own counter, so the value read differs | Pass `--mask-csr time,timeh`, which ignores the value read and whatever is computed from it (the memory-mapped `mtime` takes `--mask-mmio BASE:SIZE`) |
| `mcycle`, `cycle`, `mhpmcounter`, `hpmcounter` | They count cycles and events of the hardware, which Spike does not model | Pass to `--mask-csr` the counters the program reads, by name (`mcycle`, `cycle`) or number |
| Asynchronous interrupts (`MTIP`, `MSIP`, `MEIP`) | The interrupt arrives in a hardware cycle, and Spike does not take it at the same point of the program | Compare only programs with no asynchronous interrupt, or inject the interrupt in Spike at the same `pc` |
| Exceptions | Spike writes no commit line for the instruction that raises the exception and shows the handler next | Drops the record with `trap = 1`, counts the drop and checks the `pc` of the next record |
| `--mask-interrupts` | The comparator skips the handler of every record with `intr`, which here also marks the exception handler | Use the option only on programs with no exception |
| Access faults (`PRIV_ACCESS_FAULTS`) | The memory map of the core differs from that of Spike, which has its own | Run Spike with the same map or avoid the access outside it |

## 6. Data Path to the Record

With `rvfi_trace` at `true`, the core instantiates two entities. `trace_pipe` (`src/trace/trace_pipe.vhd`) carries the data of each instruction alongside the pipeline, from ID to WB, with one stage per barrier register (ID/EX, EX/MEM and MEM/WB) and the enable of each one. `trace_retire` (`src/trace/trace_retire.vhd`) is combinational and assembles the record in WB from that data and from the write that the WB stage performs on the register file. With `ISA_ZILSD`, `trace_pair` (`src/trace/trace_pair.vhd`) keeps the access of the first micro-operation of a pair and joins it to the record of the second. In Debug Mode `trace_pipe` marks every cycle, and what runs in it does not show in the record. With `rvfi_trace` at `false` the record uses none of them.

| Data | Source | Stage where it enters |
| :--- | :--- | :--- |
| `insn` | Output of the IF/ID register | ID/EX |
| `pc_rdata` | `pc` of the instruction, output of the IF/ID register | ID/EX |
| `rs1_addr`, `rs2_addr` | Indices that the ID stage extracts from the instruction | ID/EX |
| `rs1_rdata`, `rs2_rdata` | Values after forwarding, the operands the instruction uses in EX | EX/MEM |
| `pc_wdata` | Trap vector, `mepc` on an `MRET`, target of the taken branch or jump, or `pc + 4` | EX/MEM |
| `mem_addr` | Effective address, the sum of the ALU adder, in bytes and unaligned | EX/MEM |
| `mem_wdata`, `mem_wmask` | Aligned data and byte mask of the store | EX/MEM |
| `intr` | Mark that a trap arms and the next instruction to leave EX takes | EX/MEM |

Validity does not go through `trace_pipe`, and it is the pipeline's own (`memwb_valid`, in the first cycle of the instruction in WB). The exception is what the pipeline discards, so `trace_pipe` marks it with a pulse of its own, one cycle long. The EX exception travels with the data to WB. The MEM one clears the MEM/WB register even with the pipeline stopped, so its data goes to WB in the same cycle.

`trace_retire` decides from the instruction which fields stay at zero: the sources it does not read, the destination when nothing is written and the memory fields outside loads and stores.

## 7. Verification

| Where | What it checks |
| :--- | :--- |
| Per-entity tests (`make test`) | The path to WB, the assembly of the record, the fields of each instruction class, the whole sequence under interrupts and the file format |
| Formal proofs (`make formal`) | The field rules in `trace_retire`, by induction, and the path and the `trap` and `intr` marks in `trace_pipe`, bounded to 8 cycles ([FORMAL.md](../formal/FORMAL.md)) |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
