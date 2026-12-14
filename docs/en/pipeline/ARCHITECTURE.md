# 5-Stage Pipelined RV32 Processor Architecture

This document describes the microarchitectural organization of the processor, the structural decomposition into five stages, the handling of data and control hazards, and the integration of the `M`, `Zicsr`, and `Zifencei` extensions.

![Pipeline Diagram](../../img/multi-stage-rv32m_pipeline_final-Pipeline.jpg)

## 1. Overview and Structural Decomposition

The processor executes the 32-bit RISC-V instruction set in an in-order 5-stage pipeline synchronized on the rising edge of a single clock (`i_clk`). The structural top level connects exclusively the five stage entities and the four inter-stage barrier registers:

```text
┌──────────┐  reg_if_id  ┌──────────┐  reg_id_ex  ┌──────────┐  reg_ex_mem  ┌───────────┐  reg_mem_wb  ┌──────────┐
│ stage_if │ ──────────► │ stage_id │ ──────────► │ stage_ex │ ───────────► │ stage_mem │ ───────────► │ stage_wb │
└──────────┘             └──────────┘             └──────────┘              └───────────┘              └──────────┘
     ▲                        │                       ▲  ▲                                                  │
     │                        ▼                       │  │                                                  │
     │                  ┌──────────┐       ┌──────────────────────┐                                         │
     │                  │   HDU    │       │   Forwarding Unit    │                                         │
     │                  │ (stall)  │       │  EX/MEM and MEM/WB   │                                         │
     │                  └──────────┘       └──────────────────────┘                                         │
     └───────────────────────────────────────── wb_data / PC redirection ◄──────────────────────────────────┘
```

| Layer | Architectural role |
| :--- | :--- |
| Stage 1 (IF) | Holds the Program Counter (PC), computes $\text{PC} + 4$, selects the next PC source, and decodes the instruction fetch region across Boot memory, instruction memory, and bus instruction cache |
| IF/ID Barrier | Registers validity (`o_valid`), `o_pc`, `o_pc4`, and the instruction `o_inst`, responding to freeze (`i_en = '0'`) and discard (`i_flush = '1'`); the discard clears only the valid bit and the `opcode` of the instruction |
| Stage 2 (ID) | Decodes base RV32I and active-extension control signals, extends the 32-bit immediate, reads `rs1` and `rs2` from the register file with internal write-through bypass, and detects load-use hazards |
| ID/EX Barrier | Registers read operands, extended immediate, `rs1`, `rs2`, and `rd` indices, the forwarding selector, and all control signals for execution, memory, and write-back; the discard clears only the control signals and the valid bit, and the data fields stay as they were |
| Stage 3 (EX) | Applies operand forwarding, executes ALU operations, coordinates the multi-cycle multiplier/divider (`M`), evaluates branches and jumps (`BRANCH`, `JAL`, `JALR`), formats memory stores, and processes CSRs, exceptions, and `FENCE.I` |
| EX/MEM Barrier | Registers the final execution result, store data and byte mask, destination `rd`, and memory/write-back control signals |
| Stage 4 (MEM) | Decodes the effective address across the data port of the instruction memory, direct data memory, and the external port, asserting `o_ext_wait` while the external slave has not yet responded and raising the access fault when it answers with `i_ext_error` |
| MEM/WB Barrier | Registers the execution result `o_alu_out`, destination `o_rd`, and the read-extension and write-back selectors |
| Stage 5 (WB) | Selects the raw word returned by the accessed memory, applies byte/halfword alignment and sign or zero extension, and chooses the final datum written to the register file |

## 2. Hazard Handling

### 2.1. Data Forwarding (RAW Forwarding)

The ID stage compares the source registers of the instruction being decoded against the destinations of the three instructions ahead (ID/EX, EX/MEM and MEM/WB), and the resulting select is registered in ID/EX. On the next cycle the EX stage takes each operand from EX/MEM, from MEM/WB or from the WB2 register, which holds the final write-back datum of the previous cycle. Forwarding occurs only when the instruction ahead is valid, enables register writeback, and targets a register other than `x0`.

When more than one of these stages writes the same source register, the one closest to EX takes priority because it holds the most recent value in program order:

| Code (`o_fwd_rs1` / `o_fwd_rs2`) | Source selected in the EX 4x1 mux | Activation condition |
| :--- | :--- | :--- |
| `"00"` | Value read from the register file in the ID stage (`i_rs1_val` / `i_rs2_val`) | No active dependency |
| `"10"` | Result computed in the EX stage and registered in EX/MEM (`i_exmem_alu_out`) | The instruction in EX/MEM is valid, writes a register and `rd` is the source read |
| `"01"` | EX result registered in MEM/WB (`i_memwb_alu_out`) | The instruction in MEM/WB is valid, writes a register and `rd` is the source read (without a match in EX/MEM) |
| `"11"` | Final write-back datum registered in WB2 (`i_wb2_data`) | The instruction in WB2 wrote the source register read (without a match in EX/MEM or MEM/WB) |

The aligned and extended datum of a load exists only at the end of the WB stage, so it is never forwarded from MEM/WB: the load is forwarded from the WB2 register, and source `"01"` carries only EX results, which are already registered. The register file is written from WB2 and has internal write-through bypass via 2x1 multiplexers on the `o_rs1` and `o_rs2` read ports, so an instruction in ID reads the value WB2 is writing in the same cycle.

### 2.2. Load-Use Hazard Stall

Because the datum of a load reaches the WB2 register two stages after MEM, an instruction in ID that depends on a load in the EX stage (`i_idex_ld = '1'`, the registered load bit with `rd /= x0`) or in the MEM stage (`i_exmem_ld = '1'`, the same registered bit) must wait until the load is in WB. That costs two cycles for an immediate dependency and one when an instruction sits between the load and its consumer:

1. The hazard detection unit checks the `opcode` of the instruction in ID to determine whether it actually reads `rs1` (`OP`, `OP_IMM`, `LOAD`, `STORE`, `BRANCH`, `JALR`, `SYSTEM`) and whether it actually reads `rs2` (`OP`, `STORE`, `BRANCH`), avoiding false stalls when the `rs2` bit field is part of an immediate.
2. When the hazard is confirmed, the HDU deasserts `o_pc_we` and `o_ifid_we` (freezing the PC and the IF/ID register) and asserts `o_bubble_sel = '1'`.
3. The bubble multiplexer (`bubble_mux`) zeroes the four side-effect control signals (`o_we_reg`, `o_we_ram`, `o_re_ram`, and `o_en_ram`) and the ID stage marks `o_idex_valid = '0'`, injecting a `NOP` into the ID/EX register.

### 2.3. Control Hazards and PC Redirection

Conditional branches, unconditional jumps, exceptions, and `FENCE.I` barriers are resolved in the EX stage under an *assume-not-taken* speculative policy. The next-PC selector in the IF stage follows this priority order:

| Priority | Selection in the IF stage | Next-PC source | Condition |
| :--- | :--- | :--- | :--- |
| 1 (highest) | `pc_src` = `PC_SRC_REDIRECT` (`"11"`) | `i_redirect_pc` (`mepc` on `MRET`, $\text{PC} + 4$ on `FENCE.I`, `mtvec` or the vector on trap) | Trap, `MRET` or `FENCE.I` in the EX stage |
| 2 | Registered redirect (`i_late_take`), outside the multiplexer | Target registered in `core`: $\text{PC} + \text{imm}$ from the dedicated adder (branch and `JAL`) or $((\text{rs1} + \text{imm}) \land \texttt{0xFFFFFFFE})$ from the ALU adder (`JALR`) | Branch or jump taken in EX on the previous cycle |
| 3 | `pc_src` = `PC_SRC_PC4` with replay (`i_replay`) | Address of the instruction in IF/ID | The instruction fetched was not in the instruction cache |
| 4 (default) | `pc_src` = `PC_SRC_PC4` (`"00"`) | $\text{PC} + 4$ | Normal sequential flow |

A taken branch or jump is resolved in EX and applied in the following cycle. When it leaves EX while the pipeline is advancing (`pipe_run = '1'`) and without a trap, the `core` registers the decision and the target (of the `JALR` or of the branch and `JAL`), and in the following cycle the PC loads that target through the branch input and `reg_if_id`, `reg_id_ex` and `reg_ex_mem` receive `i_flush = '1'`, discarding the three wrong-path instructions. Trap, `MRET` and `FENCE.I` empty `reg_if_id` and `reg_id_ex` in the same cycle.

Two instructions spend one wait cycle in EX, which stops the whole pipeline. One is any CSR instruction, because the value read comes from a register. The other is the conditional branch whose target is not a multiple of 4, so that the address exception uses the registered condition.

### 2.4. Global Multi-Cycle Stall Coordination

The stall conditions of the EX and MEM stages pause pipeline progression. `mis_stall` is step 1 of an access that crosses the word, and `csr_wait` is the EX wait cycle:

$$
\begin{aligned}
\text{base\_run} &= \neg (\text{muldiv\_stall} \lor \text{sdram\_wait} \lor \text{csr\_wait} \lor \text{mis\_stall}) \\
\text{pipe\_run} &= \text{base\_run} \land \neg \text{fencei\_busy} \\
\text{pipe\_stall} &= \text{muldiv\_stall} \lor \text{sdram\_wait} \lor \text{csr\_wait} \lor \text{fencei\_busy} \lor \text{mis\_stall}
\end{aligned}
$$

- While `muldiv_stall`, `sdram_wait`, `csr_wait` or `mis_stall` is `'1'`, `base_run` is `'0'`, freezing `reg_id_ex`, `reg_ex_mem`, and `reg_mem_wb`, as well as the PC and `reg_if_id` via `pipe_stall` in the HDU.
- While `fencei_busy = '1'` (waiting for a write-back data-cache flush to finish) with `base_run = '1'`, the front of the pipeline (`PC`, `IF/ID`, and `ID/EX`) remains held (`pipe_run = '0'`), `reg_ex_mem` receives `i_flush = '1'` (injecting bubbles), and `reg_mem_wb` keeps advancing to drain pending data-memory accesses.

## 3. ISA Extensions

### 3.1. M Extension (Integer Multiplication and Division)

Instructions, semantics and implementation details of `M`: [ISA/M/instructions.md](../ISA/M/instructions.md) and [ISA/M/description.md](../ISA/M/description.md). Multiplication alone (`Zmmul`) is in [ISA/Zmmul/instructions.md](../ISA/Zmmul/instructions.md) and [ISA/Zmmul/description.md](../ISA/Zmmul/description.md).

When `ISA_M = true`, the `m_decode` decoder in the ID stage recognizes R-type instructions with `opcode = OPCODE_OP` (`"0110011"`) and `funct7 = FUNCT7_MULDIV` (`"0000001"`), asserting `o_is_muldiv = '1'`, `o_we_reg = '1'`, and `o_sel_pc_rs1 = '1'`.

With `ISA_ZMMUL = true` and `ISA_M = false` (the Zmmul extension), `m_decode` recognizes only the four multiplications (`funct3(2) = '0'`) and `multdiv` does not instantiate the divider. `DIV`, `DIVU`, `REM` and `REMU` have no owner, and the control unit treats them as illegal instructions.

In the EX stage, the `multdiv` unit internally generates a single start pulse (`start_pulse`) on the first cycle in which a valid instruction enters EX, latches `i_funct3` in a dedicated register throughout the operation, and triggers the corresponding operator:

| Internal operator | Instructions served | Latency | Corner-case handling |
| :--- | :--- | :--- | :--- |
| DSP-block multiplier (`dsp_multiplier_rv32`, default) or radix-2 Booth (`booth_multiplier_rv32`, with `FAST_MULTIPLIER` false) | `MUL`, `MULH`, `MULHSU`, `MULHU` | 3 cycles (DSP) / 33 cycles (Booth) | The upper signed 32-bit product receives post-multiplication correction via 32-bit adders for unsigned operands (`MULHSU` and `MULHU`) |
| 34-bit non-restoring divider (`non_restoring_divider_rv32`) | `DIV`, `DIVU`, `REM`, `REMU` | 35 cycles (normal case) / 2 cycles (special cases) | Division by zero returns quotient `0xFFFFFFFF` and remainder equal to the dividend; signed overflow ($-2^{31} / -1$) returns quotient `0x80000000` and remainder `0` |

The `o_stall` signal stays active while the operator is busy (`busy = '1'`) and during the completion pulse cycle (`done = '1'`), ensuring that the internal output register captures the final result before releasing the pipeline.

#### 3.1.1. Pair fusion

The M chapter recommends running `MULH[[S]U]` followed by `MUL`, and `DIV[U]` followed by `REM[U]`, once when they have the same operands. `multdiv` follows it through the `muldiv_fusion` entity, which keeps the last operation that ended in full: both operands, the `funct3` and the complete result (the 64-bit signed product, without the correction of the unsigned modes, or the quotient and remainder pair).

| Aspect | Behavior |
| :--- | :--- |
| Hit rule | The same values in both operands, an operation of the same family (any multiplication, `DIV`/`REM` or `DIVU`/`REMU`) and an operation other than the recorded one. The comparison is by value, not by register name, so a hit is correct whatever the source and destination registers are |
| When it compares | In the cycle after the start, with the operands already held in the EX stage |
| Sequence of a hit | Start (cycle 0), comparison (cycle 1), end (cycle 2): the running unit is aborted and the result comes from the record, with the high-half correction applied for the mode of the second instruction. The stall lasts 3 cycles, against 4 for a DSP multiplication (35 with Booth) and 37 for a division in full |
| What does not fuse | The repeat of the same operation, other values, another family, a signed division followed by an unsigned one, and a different operation in between (the record holds the last one only) |
| Record | Valid from the first operation that ended in full; only reset invalidates it. A fused operation does not change it |
| Event | Zihpm counts every fused operation in event 9 |

### 3.2. Zicsr Extension and Trap Handling

The instruction specification and the full implementation description are in [instructions.md](../ISA/Zicsr/instructions.md) and [description.md](../ISA/Zicsr/description.md).

When `ISA_ZICSR = true`, the `csr_decode` decoder in the ID stage identifies the `OPCODE_SYSTEM` class (`"1110011"`), forces I-type immediate extraction (`instr[31:20]`) to carry the 12-bit CSR address into EX, and asserts `o_is_csr = '1'` and `o_we_reg = '1'` for the six CSR access instructions (`CSRRW`, `CSRRS`, `CSRRC`, `CSRRWI`, `CSRRSI`, `CSRRCI`).

In the EX stage:

1. The `csr_file` bank delivers the current CSR value (`o_rdata`) from a register, after one wait cycle in EX, and, on the rising clock edge when `i_commit = i_is_csr and i_valid and i_pipe_run`, atomically updates the register according to `i_op(1 downto 0)` (`"01"` = direct write, `"10"` = bit set, `"11"` = bit clear). In `CSRRS`/`CSRRC` operations with a zero source operand (`rs1 = x0` or `zimm = 0`), no write is performed.
2. The `trap_unit` checks for jump/branch target address misalignment (`mcause = 0`), illegal `SYSTEM` instruction or CSR access (`mcause = 2`), `EBREAK` (`mcause = 3`), and `ECALL` (`mcause = 11`), as well as `MRET` return. With Zicsr, the effective address of loads (`mcause = 4`) and stores (`mcause = 6`) is not checked in EX but in MEM, by another instance of the same unit that reads the address already registered in `EX/MEM`.
3. On an exception (`o_trap_take = '1'`), `reg_ex_mem` is flushed to cancel the faulting instruction's side effects, `csr_file` copies `MIE` into `MPIE`, clears `MIE`, keeps the PC, the cause and the trap value in trap registers that write `mepc`, `mcause` and `mtval` in the next cycle (the instruction in EX in that cycle is a bubble), and the PC is redirected to `mtvec`.

The load or store address exception is taken in the MEM stage, in the first cycle the access gets there. Since the instruction in MEM is older than the one in EX, the exception has priority over those of EX and discards the EX instruction entirely: none of its CSR write, branch, `MRET`, `FENCE.I` or retirement takes effect. The faulting access never reaches the memory, `MEM/WB` is cleared so that it does not write `rd`, and `EX/MEM` carries the PC and the `funct3` of the access for `mepc` and the check. The EX retirement is added to `minstret` one cycle later and the MEM exception cancels it, so the faulting access does not count as a retired instruction; a read of `instret` already sees the pending retirement.

### 3.3. Zifencei Extension

When `ISA_ZIFENCEI = true`, the `fencei_unit` in the EX stage detects the `FENCE.I` instruction (`opcode = OPCODE_MISC_MEM` and `funct3 = FUNCT3_FENCE_I`). Without a write-back data cache (`MEM_L1D = false`), it pulses `o_take = '1'` immediately when `i_run = '1'`. With a data cache (`MEM_L1D = true`), it holds the instruction for one cycle so that the older stores reach the cache, requests a flush (`o_flush_req = '1'`), holds `o_busy = '1'` until `i_dc_done = '1'` is received, and then pulses `o_take = '1'`, invalidating the external instruction cache (`o_ic_inval = '1'`), flushing `IF/ID` and `ID/EX`, and redirecting the PC to $\text{PC} + 4$.

### 3.4. Zicntr Extension

The full description of the counters is in [ISA/Zicntr](../ISA/Zicntr/description.md) and, for Zihpm, in [ISA/Zihpm](../ISA/Zihpm/description.md).

When `ISA_ZICNTR = true` (which implies `ISA_ZICSR`), `csr_file` instantiates three 64-bit counters, each made of two 32-bit halves with a registered carry between them. A read adds the pending carry to the high half, so a `csrr` of `cycleh` right after the low half wraps already sees the correct value.

| Counter | Increments | Addresses (low/high) | Read-only mirror |
| :--- | :--- | :--- | :--- |
| `mcycle` | Every core clock cycle, stall cycles included | `0xB00` / `0xB80` | `cycle`: `0xC00` / `0xC80` |
| `minstret` | Every `i_retire` pulse: a valid instruction in EX, pipeline running, no exception | `0xB02` / `0xB82` | `instret`: `0xC02` / `0xC82` |
| `time` | Every `tick_cycles` cycles (50 gives 1 MHz at 50 MHz), through a tick divider; with the `time_external` generic, mirrors the `mtime` of port `i_mtime` | read-only | `time`: `0xC01` / `0xC81` |

`mcycle` and `minstret` accept a write to each half; a write wins over the increment of its own cycle. Writing `cycle`, `time` or `instret` is an illegal access (`mcause = 2`). Without `ISA_ZICNTR` all these addresses are unknown and accessing them is illegal.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
