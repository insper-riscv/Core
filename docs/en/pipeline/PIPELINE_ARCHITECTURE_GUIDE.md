# RV32 Pipeline Stages and Signals Guide

This guide details the inputs, outputs, internal components, and control encodings of each of the five pipeline stages and four inter-stage barrier registers of the processor.

## 1. Structural Top Level and Pipeline Stages

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/pipeline-dark.svg">
  <img src="../../figuras/pipeline-light.svg" alt="Pipeline overview">
</picture>

The processor is divided into five stage entities located in `core/` and four barrier registers in `shared/`, interconnected by the top level `src/core/core.vhd`:

| Order | Entity | File | Primary function |
| :--- | :--- | :--- | :--- |
| 1 | `stage_if` | `src/core/stage_if.vhd` | Next-PC source selection, $\text{PC} + 4$ increment, code-region decoding (Boot memory, direct instruction memory, bus instruction cache), and fetch-wait control |
| Barrier 1 | `reg_if_id` | `src/shared/reg_if_id.vhd` | Synchronous registration of `o_valid`, `o_pc`, `o_pc4`, and `o_inst` between IF and ID |
| 2 | `stage_id` | `src/core/stage_id.vhd` | RV32I and active-extension decoding, immediate extension, register-file read/write, load-use hazard detection, and bubble insertion |
| Barrier 2 | `reg_id_ex` | `src/shared/reg_id_ex.vhd` | Synchronous registration of operands, immediate, register indices, and control signals between ID and EX |
| 3 | `stage_ex` | `src/core/stage_ex.vhd` | Operand forwarding, ALU execution, MulDiv unit, CSR file and Trap Unit, `FENCE.I` unit, branch target calculation, and store alignment |
| Barrier 3 | `reg_ex_mem` | `src/shared/reg_ex_mem.vhd` | Synchronous registration of EX result, store data and byte mask, destination `rd`, and memory/WB controls between EX and MEM |
| 4 | `stage_mem` | `src/core/stage_mem.vhd` | Data-space decoding (port 2 of the instruction memory, direct data memory, and external port), access fault by `i_ext_error`, and wait control `o_ext_wait` |
| Barrier 4 | `reg_mem_wb` | `src/shared/reg_mem_wb.vhd` | Synchronous registration of `o_alu_out`, `o_rd`, `o_we_reg`, `o_ext_ram_op`, and `o_wb_sel` between MEM and WB |
| 5 | `stage_wb` | `src/core/stage_wb.vhd` | Selection of the word read from memory, byte/halfword extension (`extender_ram`), and selection of the final value written to the register file |

## 2. Stage-by-Stage Breakdown

### 2.1. Stage 1: Instruction Fetch (`stage_if` and `pc_fetch`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/if-dark.svg">
  <img src="../../figuras/if-light.svg" alt="IF stage">
</picture>

The IF stage selects the next instruction address through the `pc_src` code (`pc_src_st`) defined in `src/shared/pc_src_consts.vhd`:

| Constant | Code | Source selected in the `mux_4x1` of `pc_fetch` |
| :--- | :--- | :--- |
| `PC_SRC_PC4` | `"00"` | $\text{PC} + 4$ computed by the `inst_pc4_adder` adder |
| `PC_SRC_BRANCH` | `"01"` | `i_branch_target` ($\text{PC} + \text{imm}$, for a taken `BRANCH` or `JAL`) |
| `PC_SRC_JALR` | `"10"` | `i_jalr_target` ($((\text{rs1} + \text{imm}) \land \texttt{0xFFFFFFFE})$, for `JALR`) |
| `PC_SRC_REDIRECT` | `"11"` | `i_redirect_pc` (`mepc` on `MRET`, $\text{PC} + 4$ on `FENCE.I`, or `mtvec` on exception) |

`stage_if` drives only `PC_SRC_PC4` and `PC_SRC_REDIRECT` on `pc_src`. A taken branch or jump arrives registered on the `i_late_take` signal, which overrides the multiplexer when there is no redirection. When the instruction cache did not have the instruction, the `PC + 4` input carries its address, and the PC fetches it again.

Instruction fetch address (`if_pc`) decoding uses the bounds from `src/shared/mem_map_consts.vhd`:

| Address range (`if_pc`) | Selected region | Word delivered on `o_instr` |
| :--- | :--- | :--- |
| `< BOOT_MEMORY_END` (`0x00001000`) | Boot memory | `i_boot_memory_data` |
| `[FLASH_BASE, FLASH_END)` with `FLASH_ON_BUS` false | Instruction memory (port 1) | `i_flash_data` |
| On the bus (instruction memory with `FLASH_ON_BUS`, data memory with `RAM_ON_BUS`) or outside the three regions | Bus instruction cache (`o_ic_sel = '1'`) | `i_ic_data` (with `i_ic_ready = '0'`, clears `o_instr_valid` and the PC repeats the fetch) |

### 2.2. Stage 2: Instruction Decode and Register Read (`stage_id`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/id-dark.svg">
  <img src="../../figuras/id-light.svg" alt="ID stage">
</picture>

The ID stage comprises the sub-blocks below:

1. **Base control unit (`control_unit`):** decodes `i_inst` to produce `o_sel_pc4_alu`, `o_ext_imm_op`, `o_wb_sel`, `o_we_reg`, `o_ext_ram_op`, `o_sel_rs2_imm`, `o_sel_pc_rs1`, `o_alu_op`, `o_we_ram`, `o_re_ram`, `o_en_ram`, `o_opcode`, and `o_funct3`.
2. **RV32M decoder (`m_decode`, when `ISA_ZMMUL` is `true`):** asserts `o_is_muldiv = '1'`, `o_we_reg = '1'`, and `o_sel_pc_rs1 = '1'` when `opcode = OPCODE_OP` and `funct7 = FUNCT7_MULDIV`.
3. **Zicsr decoder (`csr_decode`, when `ISA_ZICSR = true`):** asserts `o_use_imm_i = '1'` for the entire `OPCODE_SYSTEM` class and asserts `o_is_csr = '1'` and `o_we_reg = '1'` when `funct3` is neither `"000"` nor `"100"`. The `zicond_decode`, `zimop_decode`, `zihintntl_decode` and `zihintpause_decode` decoders each come with the constant of their extension.
4. **Immediate extender (`extender_imm`):** reconstructs the 32-bit immediate according to `src/shared/ext_imm_consts.vhd`, as the table below shows.

| Constant | Code | Format and extension operation |
| :--- | :--- | :--- |
| `EXT_IMM_U` | `"000"` | $\text{instr}[31\ldots 12] \ll 12$ (`LUI`, `AUIPC`) |
| `EXT_IMM_I` | `"001"` | $\text{sext}(\text{instr}[31\ldots 20])$ (arithmetic I-type, loads, `JALR`, CSR address) |
| `EXT_IMM_I_SHAMT` | `"010"` | $\text{zext}(\text{instr}[24\ldots 20])$ (`SLLI`, `SRLI`, `SRAI`) |
| `EXT_IMM_J` | `"011"` | $\text{sext}(\text{instr}[31] \,\&\, \text{instr}[19\ldots 12] \,\&\, \text{instr}[20] \,\&\, \text{instr}[30\ldots 21] \,\&\, \texttt{'0'})$ (`JAL`) |
| `EXT_IMM_S` | `"100"` | $\text{sext}(\text{instr}[31\ldots 25] \,\&\, \text{instr}[11\ldots 7])$ (`SB`, `SH`, `SW`) |
| `EXT_IMM_B` | `"101"` | $\text{sext}(\text{instr}[31] \,\&\, \text{instr}[7] \,\&\, \text{instr}[30\ldots 25] \,\&\, \text{instr}[11\ldots 8] \,\&\, \texttt{'0'})$ (`BEQ`..`BGEU`) |

5. **Register file (`reg_file`):** 32 32-bit registers (`x0` hardwired to zero and `x1`..`x31` instantiated with `generic_register`), write decoding via `onehot_decoder`, dual combinational read via `mux_tree`, and write-through bypass via `mux_2x1` when `i_enable = '1'` and the read address matches `i_rd /= x0`.
6. **Hazard detection (`hazard_detection_unit`) and bubble insertion (`bubble_mux`):** freezes PC and IF/ID (`o_pc_we = '0'`, `o_ifid_we = '0'`) and zeroes `o_we_reg`, `o_we_ram`, `o_re_ram`, and `o_en_ram` (`o_bubble_sel = '1'`) during load-use hazards or multi-cycle stalls (`i_pipe_stall = '1'`).
7. **Forwarding comparison (`forwarding_match`):** compares `rs1` and `rs2` of the instruction in ID with the destination `rd` of the three instructions ahead of it (ID/EX, EX/MEM, and MEM/WB), which will be in EX/MEM, MEM/WB, and WB2 in the next cycle. A destination of `x0`, or one without a valid register write, never matches, and the validity of each instruction ahead already accounts for the discard it suffers on the same clock edge. The three match bits of each operand (`fwd_match_st`, positions `FWD_MATCH_EXMEM`, `FWD_MATCH_MEMWB`, and `FWD_MATCH_WB2` of `src/shared/fwd_consts.vhd`) go through `forwarding_unit`, which picks the newest source that matches, and the resulting 2-bit selector is registered in ID/EX in `FWD_COPIES` copies per operand.

### 2.3. Stage 3: Execute (`stage_ex`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/ex-dark.svg">
  <img src="../../figuras/ex-light.svg" alt="EX stage">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/multdiv-dark.svg">
  <img src="../../figuras/multdiv-light.svg" alt="multdiv unit">
</picture>

In the EX stage:

1. **Forwarding:** selects each operand (`ex_fwd_rs1_val` and `ex_fwd_rs2_val`) via `mux_4x1` from the ID/EX value (`"00"`), the EX result registered in MEM/WB (`"01"`), the EX/MEM result (`"10"`), or the final WB datum registered in WB2 (`"11"`). The choice arrives already resolved from the ID stage and registered in ID/EX, and each of the `FWD_COPIES` copies of the selector drives one slice of the multiplexer, so EX compares neither indices nor valid bits.
2. **ALU input selection:** two `mux_2x1` multiplexers select operand A (`i_pc` when `i_sel_pc_rs1 = '0'`, or `ex_fwd_rs1_val` when `'1'`) and operand B (`ex_fwd_rs2_val` when `i_sel_rs2_imm = '0'`, or `i_imm` when `'1'`).
3. **ALU (`alu`):** executes the operation defined in `src/shared/alu_consts.vhd`, as the table below shows.

| Constant | Code | Operation on `o_d` | `o_branch` flag |
| :--- | :--- | :--- | :--- |
| `ALU_ADD` | `"00000"` | `unsigned(i_a) + unsigned(i_b)` | `'0'` |
| `ALU_SLL` | `"00001"` | `i_a << unsigned(i_b[4:0])` | `'0'` |
| `ALU_XOR` | `"00100"` | `i_a xor i_b` | `'0'` |
| `ALU_SRL` | `"00101"` | `unsigned(i_a) >> unsigned(i_b[4:0])` | `'0'` |
| `ALU_OR` | `"00110"` | `i_a or i_b` | `'0'` |
| `ALU_AND` | `"00111"` | `i_a and i_b` | `'0'` |
| `ALU_SUB` | `"01000"` | `unsigned(i_a) - unsigned(i_b)` | `'0'` |
| `ALU_SLT` | `"01010"` | `1` if `signed(i_a) < signed(i_b)`, else `0` | `'0'` |
| `ALU_SLTU` | `"01011"` | `1` if `unsigned(i_a) < unsigned(i_b)`, else `0` | `'0'` |
| `ALU_SRA` | `"01101"` | `signed(i_a) >> unsigned(i_b[4:0])` | `'0'` |
| `ALU_JALR` | `"10000"` | `(unsigned(i_a) + unsigned(i_b)) & ~1` | `'0'` |
| `ALU_LUI` | `"10001"` | `i_b` (operand A forced to zero) | `'0'` |
| `ALU_BEQ` | `"11000"` | `0` | `'1'` if `i_a = i_b` |
| `ALU_BNE` | `"11001"` | `0` | `'1'` if `i_a /= i_b` |
| `ALU_BLT` | `"11100"` | `0` | `'1'` if `signed(i_a) < signed(i_b)` |
| `ALU_BGE` | `"11101"` | `0` | `'1'` if `signed(i_a) >= signed(i_b)` |
| `ALU_BLTU` | `"11110"` | `0` | `'1'` if `unsigned(i_a) < unsigned(i_b)` |
| `ALU_BGEU` | `"11111"` | `0` | `'1'` if `unsigned(i_a) >= unsigned(i_b)` |

The encoding of the operation code and the shared adder-subtractor are described in [ULA.md](../ISA/I/ULA.md).

4. **EX result selection:** the sources other than the ALU are gathered in parallel, with the priority PC + 4 (`JAL` and `JALR`), multiplier and divider, CSR and Zicond. The ALU result, the last to be ready, enters only a final AND-OR, enabled when none of the other sources applies.
5. **Store alignment (`store_manager`):** shifts `ex_fwd_rs2_val` into the byte lanes matching bits `[1:0]` of the effective address (the ALU adder output) and produces the 4-bit mask `o_store_byte_mask` (`"1111"` for `SW`, `"0011"`/`"1100"` for `SH`, and `"0001"`/`"0010"`/`"0100"`/`"1000"` for `SB`).

### 2.4. Stage 4: Data Memory Access (`stage_mem`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/mem-dark.svg">
  <img src="../../figuras/mem-light.svg" alt="MEM stage">
</picture>

The MEM stage decodes the effective address `i_alu_out` using the bounds in `src/shared/mem_map_consts.vhd`:

| Address range (`i_alu_out`) | Triggered memory subsystem | Active signals |
| :--- | :--- | :--- |
| `< BOOT_MEMORY_END` and `[FLASH_BASE, FLASH_END)` with `FLASH_ON_BUS` false | Instruction memory (port 2, read-only) | `o_flash_addr2`, `o_flash_rden2 = i_re_ram and access_valid and is_flash_data` |
| `[RAM_BASE, RAM_END)` with `RAM_ON_BUS` false | Direct data memory (1-cycle latency) | `o_ram_addr`, `o_ram_wdata`, `o_ram_byteena`, `o_ram_en`, `o_ram_wren`, `o_ram_rden` |
| The rest: the instruction and data memories on the bus and everything outside the three regions | External port | `o_ext_addr`, `o_ext_wdata`, `o_ext_byteena`, `o_ext_rden`, `o_ext_wren`, `o_ext_wait = sdram_access and (not i_ext_ready)` |

### 2.5. Stage 5: Write-Back (`stage_wb`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/wb-dark.svg">
  <img src="../../figuras/wb-light.svg" alt="WB stage">
</picture>

In the WB stage, the word read in the previous cycle is selected from `i_flash_data2`, `i_ext_rdata`, or `i_ram_rdata` by the region bits `i_is_flash` and `i_is_sdram` registered in MEM/WB (a load that crosses the word is joined with `i_first_word`). The `extender_ram` module extracts the byte or halfword indicated by `i_ext_off`, the position that MEM/WB registers decoded and applies the extension mode defined in `src/shared/ext_ram_consts.vhd`:

| Constant | Code (`i_ext_ram_op`) | Alignment and extension operation |
| :--- | :--- | :--- |
| `EXT_RAM_LW` | `"000"` | Full 32-bit word (`i_data`) |
| `EXT_RAM_LH` | `"001"` | Halfword selected by `i_byte_offset(1)` with sign extension |
| `EXT_RAM_LHU` | `"010"` | Halfword selected by `i_byte_offset(1)` with zero extension |
| `EXT_RAM_LB` | `"011"` | Byte selected by `i_byte_offset(1 downto 0)` with sign extension |
| `EXT_RAM_LBU` | `"100"` | Byte selected by `i_byte_offset(1 downto 0)` with zero extension |

Finally, the `inst_mux_wb` (`mux_2x1`) multiplexer selects `o_wb_data` according to `src/shared/wb_sel_consts.vhd`:

| Constant | Code (`i_wb_sel`) | Datum selected for register-file writeback |
| :--- | :--- | :--- |
| `WB_SEL_ALU` | `"0"` | `i_alu_out` (result from the ALU, MulDiv unit, or CSR read, and the return address of `JAL` and `JALR`) |
| `WB_SEL_RAM` | `"1"` | `wb_ram_extended` (load datum formatted by `extender_ram`) |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
