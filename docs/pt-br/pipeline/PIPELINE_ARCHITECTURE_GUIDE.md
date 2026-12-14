# Guia de Estágios e Sinais do Pipeline RV32

Este guia detalha as entradas, saídas, componentes internos e códigos de controle de cada um dos cinco estágios e quatro registradores de barreira do processador.

## 1. Topo Estrutural e Estágios do Pipeline

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/pipeline-dark.svg">
  <img src="../../figuras/pipeline-light.svg" alt="Visão geral do pipeline">
</picture>

O processador é dividido em cinco entidades de estágio localizadas em `core/` e quatro registradores de barreira em `shared/`, interconectados pelo topo `src/core/core.vhd`:

| Ordem | Entidade | Arquivo | Função principal |
| :--- | :--- | :--- | :--- |
| 1 | `stage_if` | `src/core/stage_if.vhd` | Seleção de fonte do próximo PC, incremento $\text{PC} + 4$, decodificação de região de código (Memória de boot, memória de instruções direta, cache de instruções do barramento) e controle de espera de busca |
| Barreira 1 | `reg_if_id` | `src/shared/reg_if_id.vhd` | Registro síncrono de `o_valid`, `o_pc`, `o_pc4` e `o_inst` entre IF e ID |
| 2 | `stage_id` | `src/core/stage_id.vhd` | Decodificação RV32I e das extensões ativas, extensão de imediato, leitura/escrita do banco de registradores, detecção de hazard load-use e inserção de bolha |
| Barreira 2 | `reg_id_ex` | `src/shared/reg_id_ex.vhd` | Registro síncrono de operandos, imediato, índices de registradores e sinais de controle entre ID e EX |
| 3 | `stage_ex` | `src/core/stage_ex.vhd` | Forwarding de operandos, execução na ULA, unidade MulDiv, banco de CSRs e Trap Unit, unidade `FENCE.I`, cálculo de desvios e alinhamento de store |
| Barreira 3 | `reg_ex_mem` | `src/shared/reg_ex_mem.vhd` | Registro síncrono do resultado de EX, dados e máscara de bytes de store, destino `rd` e controles de memória/WB entre EX e MEM |
| 4 | `stage_mem` | `src/core/stage_mem.vhd` | Decodificação do espaço de dados (porta 2 da memória de instruções, memória de dados direta e porta externa), falha de acesso por `i_ext_error` e controle de espera `o_ext_wait` |
| Barreira 4 | `reg_mem_wb` | `src/shared/reg_mem_wb.vhd` | Registro síncrono de `o_alu_out`, `o_rd`, `o_we_reg`, `o_ext_ram_op` e `o_wb_sel` entre MEM e WB |
| 5 | `stage_wb` | `src/core/stage_wb.vhd` | Seleção da palavra lida da memória, extensão de byte/meia-palavra (`extender_ram`) e seleção do valor final de escrita no banco de registradores |

## 2. Detalhamento por Estágio

### 2.1. Estágio 1: Busca de Instrução (`stage_if` e `pc_fetch`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/if-dark.svg">
  <img src="../../figuras/if-light.svg" alt="Estágio IF">
</picture>

O estágio IF seleciona o próximo endereço de instrução por meio do código `pc_src` (`pc_src_st`) definido em `src/shared/pc_src_consts.vhd`:

| Constante | Código | Fonte selecionada no `mux_4x1` de `pc_fetch` |
| :--- | :--- | :--- |
| `PC_SRC_PC4` | `"00"` | $\text{PC} + 4$ calculado pelo somador `inst_pc4_adder` |
| `PC_SRC_BRANCH` | `"01"` | `i_branch_target` ($\text{PC} + \text{imm}$, para `BRANCH` tomado ou `JAL`) |
| `PC_SRC_JALR` | `"10"` | `i_jalr_target` ($((\text{rs1} + \text{imm}) \land \texttt{0xFFFFFFFE})$, para `JALR`) |
| `PC_SRC_REDIRECT` | `"11"` | `i_redirect_pc` (`mepc` em `MRET`, $\text{PC} + 4$ em `FENCE.I` ou `mtvec` em exceção) |

O `stage_if` gera em `pc_src` só `PC_SRC_PC4` e `PC_SRC_REDIRECT`. O desvio e o salto tomados chegam registrados pelo sinal `i_late_take`, que vence o multiplexador quando não há redirecionamento. Quando a cache de instruções não tinha a instrução, a entrada de `PC + 4` leva o endereço dela, e o PC a busca de novo.

A decodificação do endereço de busca (`if_pc`) utiliza os limites de `src/shared/mem_map_consts.vhd`:

| Faixa de endereço (`if_pc`) | Região selecionada | Palavra entregue em `o_instr` |
| :--- | :--- | :--- |
| `< BOOT_MEMORY_END` (`0x00001000`) | Memória de boot | `i_boot_memory_data` |
| `[FLASH_BASE, FLASH_END)` com `FLASH_ON_BUS` falso | Memória de instruções (porta 1) | `i_flash_data` |
| No barramento (memória de instruções com `FLASH_ON_BUS`, de dados com `RAM_ON_BUS`) ou fora das três regiões | Cache de instruções do barramento (`o_ic_sel = '1'`) | `i_ic_data` (com `i_ic_ready = '0'`, anula `o_instr_valid` e o PC repete a busca) |

### 2.2. Estágio 2: Decodificação e Leitura de Registradores (`stage_id`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/id-dark.svg">
  <img src="../../figuras/id-light.svg" alt="Estágio ID">
</picture>

O estágio ID reúne os subblocos abaixo:

1. **Unidade de controle base (`control_unit`):** decodifica `i_inst` gerando `o_sel_pc4_alu`, `o_ext_imm_op`, `o_wb_sel`, `o_we_reg`, `o_ext_ram_op`, `o_sel_rs2_imm`, `o_sel_pc_rs1`, `o_alu_op`, `o_we_ram`, `o_re_ram`, `o_en_ram`, `o_opcode` e `o_funct3`.
2. **Decodificador RV32M (`m_decode`, quando `ISA_ZMMUL` vale `true`):** ativa `o_is_muldiv = '1'`, `o_we_reg = '1'` e `o_sel_pc_rs1 = '1'` quando `opcode = OPCODE_OP` e `funct7 = FUNCT7_MULDIV`.
3. **Decodificador Zicsr (`csr_decode`, quando `ISA_ZICSR = true`):** ativa `o_use_imm_i = '1'` para toda a classe `OPCODE_SYSTEM` e ativa `o_is_csr = '1'` e `o_we_reg = '1'` quando `funct3` é diferente de `"000"` e `"100"`. Os decodificadores `zicond_decode`, `zimop_decode`, `zihintntl_decode` e `zihintpause_decode` entram cada um com a constante da sua extensão.
4. **Extensor de imediatos (`extender_imm`):** reconstrói o imediato de 32 bits de acordo com `src/shared/ext_imm_consts.vhd`, como mostra a tabela abaixo.

| Constante | Código | Formato e operação de extensão |
| :--- | :--- | :--- |
| `EXT_IMM_U` | `"000"` | $\text{instr}[31\ldots 12] \ll 12$ (`LUI`, `AUIPC`) |
| `EXT_IMM_I` | `"001"` | $\text{sext}(\text{instr}[31\ldots 20])$ (I-type aritmético, loads, `JALR`, endereço CSR) |
| `EXT_IMM_I_SHAMT` | `"010"` | $\text{zext}(\text{instr}[24\ldots 20])$ (`SLLI`, `SRLI`, `SRAI`) |
| `EXT_IMM_J` | `"011"` | $\text{sext}(\text{instr}[31] \,\&\, \text{instr}[19\ldots 12] \,\&\, \text{instr}[20] \,\&\, \text{instr}[30\ldots 21] \,\&\, \texttt{'0'})$ (`JAL`) |
| `EXT_IMM_S` | `"100"` | $\text{sext}(\text{instr}[31\ldots 25] \,\&\, \text{instr}[11\ldots 7])$ (`SB`, `SH`, `SW`) |
| `EXT_IMM_B` | `"101"` | $\text{sext}(\text{instr}[31] \,\&\, \text{instr}[7] \,\&\, \text{instr}[30\ldots 25] \,\&\, \text{instr}[11\ldots 8] \,\&\, \texttt{'0'})$ (`BEQ`..`BGEU`) |

5. **Banco de registradores (`reg_file`):** 32 registradores de 32 bits (`x0` fixo em zero e `x1`..`x31` instanciados com `generic_register`), decodificação de escrita via `onehot_decoder`, leitura combinacional dupla via `mux_tree` e bypass write-through via `mux_2x1` quando `i_enable = '1'` e o endereço lido coincide com `i_rd /= x0`.
6. **Detecção de hazards (`hazard_detection_unit`) e inserção de bolha (`bubble_mux`):** congela PC e IF/ID (`o_pc_we = '0'`, `o_ifid_we = '0'`) e zera `o_we_reg`, `o_we_ram`, `o_re_ram` e `o_en_ram` (`o_bubble_sel = '1'`) durante conflitos load-use ou stalls multiciclo (`i_pipe_stall = '1'`).
7. **Comparação do adiantamento (`forwarding_match`):** compara `rs1` e `rs2` da instrução em ID com o destino `rd` das três instruções à frente (ID/EX, EX/MEM e MEM/WB), que no ciclo seguinte estarão em EX/MEM, MEM/WB e WB2. Um destino `x0` ou sem escrita válida nunca casa, e a validade de cada instrução à frente já considera o descarte que ela sofre na mesma borda de clock. Os três bits de casamento de cada operando (`fwd_match_st`, posições `FWD_MATCH_EXMEM`, `FWD_MATCH_MEMWB` e `FWD_MATCH_WB2` de `src/shared/fwd_consts.vhd`) passam pela `forwarding_unit`, que escolhe a fonte mais nova que casa, e o seletor de 2 bits resultante é registrado em ID/EX em `FWD_COPIES` cópias por operando.

### 2.3. Estágio 3: Execução (`stage_ex`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/ex-dark.svg">
  <img src="../../figuras/ex-light.svg" alt="Estágio EX">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/multdiv-dark.svg">
  <img src="../../figuras/multdiv-light.svg" alt="Unidade multdiv">
</picture>

No estágio EX:

1. **Adiantamento:** seleciona cada operando (`ex_fwd_rs1_val` e `ex_fwd_rs2_val`) via `mux_4x1` entre o valor vindo de ID/EX (`"00"`), o resultado de EX registrado em MEM/WB (`"01"`), o resultado em EX/MEM (`"10"`) e o dado final de WB registrado em WB2 (`"11"`). A escolha já vem resolvida do estágio ID e registrada em ID/EX, e cada uma das `FWD_COPIES` cópias do seletor comanda uma fatia do multiplexador, de modo que EX não compara índices nem validades.
2. **Seleção de entrada da ULA:** dois multiplexadores `mux_2x1` escolhem o operando A (`i_pc` quando `i_sel_pc_rs1 = '0'`, ou `ex_fwd_rs1_val` quando `'1'`) e o operando B (`ex_fwd_rs2_val` quando `i_sel_rs2_imm = '0'`, ou `i_imm` quando `'1'`).
3. **ULA (`alu`):** executa a operação definida em `src/shared/alu_consts.vhd`, como mostra a tabela abaixo.

| Constante | Código | Operação em `o_d` | Flag `o_branch` |
| :--- | :--- | :--- | :--- |
| `ALU_ADD` | `"00000"` | `unsigned(i_a) + unsigned(i_b)` | `'0'` |
| `ALU_SLL` | `"00001"` | `i_a << unsigned(i_b[4:0])` | `'0'` |
| `ALU_XOR` | `"00100"` | `i_a xor i_b` | `'0'` |
| `ALU_SRL` | `"00101"` | `unsigned(i_a) >> unsigned(i_b[4:0])` | `'0'` |
| `ALU_OR` | `"00110"` | `i_a or i_b` | `'0'` |
| `ALU_AND` | `"00111"` | `i_a and i_b` | `'0'` |
| `ALU_SUB` | `"01000"` | `unsigned(i_a) - unsigned(i_b)` | `'0'` |
| `ALU_SLT` | `"01010"` | `1` se `signed(i_a) < signed(i_b)`, senão `0` | `'0'` |
| `ALU_SLTU` | `"01011"` | `1` se `unsigned(i_a) < unsigned(i_b)`, senão `0` | `'0'` |
| `ALU_SRA` | `"01101"` | `signed(i_a) >> unsigned(i_b[4:0])` | `'0'` |
| `ALU_JALR` | `"10000"` | `(unsigned(i_a) + unsigned(i_b)) & ~1` | `'0'` |
| `ALU_LUI` | `"10001"` | `i_b` (operando A forçado a zero) | `'0'` |
| `ALU_BEQ` | `"11000"` | `0` | `'1'` se `i_a = i_b` |
| `ALU_BNE` | `"11001"` | `0` | `'1'` se `i_a /= i_b` |
| `ALU_BLT` | `"11100"` | `0` | `'1'` se `signed(i_a) < signed(i_b)` |
| `ALU_BGE` | `"11101"` | `0` | `'1'` se `signed(i_a) >= signed(i_b)` |
| `ALU_BLTU` | `"11110"` | `0` | `'1'` se `unsigned(i_a) < unsigned(i_b)` |
| `ALU_BGEU` | `"11111"` | `0` | `'1'` se `unsigned(i_a) >= unsigned(i_b)` |

A codificação do código de operação e o somador-subtrator compartilhado estão descritos em [ULA.md](../ISA/I/ULA.md).

4. **Seleção do resultado de EX:** as fontes que não são a ULA são reunidas em paralelo, com a prioridade PC + 4 (`JAL` e `JALR`), multiplicador e divisor, CSR e Zicond. O resultado da ULA, o último a ficar pronto, entra só num E-OU final, habilitado quando nenhuma das outras fontes vale.
5. **Alinhamento de Store (`store_manager`):** desloca `ex_fwd_rs2_val` para as lanes de byte correspondentes aos bits `[1:0]` do endereço efetivo (a saída do somador da ULA) e gera a máscara de 4 bits `o_store_byte_mask` (`"1111"` para `SW`, `"0011"`/`"1100"` para `SH` e `"0001"`/`"0010"`/`"0100"`/`"1000"` para `SB`).

### 2.4. Estágio 4: Acesso à Memória de Dados (`stage_mem`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/mem-dark.svg">
  <img src="../../figuras/mem-light.svg" alt="Estágio MEM">
</picture>

O estágio MEM decodifica o endereço efetivo `i_alu_out` conforme os limites de `src/shared/mem_map_consts.vhd`:

| Faixa de endereço (`i_alu_out`) | Subsistema de memória acionado | Sinais ativos |
| :--- | :--- | :--- |
| `< BOOT_MEMORY_END` e `[FLASH_BASE, FLASH_END)` com `FLASH_ON_BUS` falso | Memória de instruções (porta 2, somente leitura) | `o_flash_addr2`, `o_flash_rden2 = i_re_ram and access_valid and is_flash_data` |
| `[RAM_BASE, RAM_END)` com `RAM_ON_BUS` falso | Memória de dados direta (1 ciclo de latência) | `o_ram_addr`, `o_ram_wdata`, `o_ram_byteena`, `o_ram_en`, `o_ram_wren`, `o_ram_rden` |
| O restante: as memórias de instruções e de dados no barramento e tudo fora das três regiões | Porta externa | `o_ext_addr`, `o_ext_wdata`, `o_ext_byteena`, `o_ext_rden`, `o_ext_wren`, `o_ext_wait = sdram_access and (not i_ext_ready)` |

### 2.5. Estágio 5: Write-Back (`stage_wb`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../figuras/wb-dark.svg">
  <img src="../../figuras/wb-light.svg" alt="Estágio WB">
</picture>

No estágio WB, a palavra lida no ciclo anterior é selecionada entre `i_flash_data2`, `i_ext_rdata` e `i_ram_rdata` pelos bits de região `i_is_flash` e `i_is_sdram` registrados em MEM/WB (um load que cruza a palavra é juntado com `i_first_word`). O módulo `extender_ram` extrai o byte ou meia-palavra segundo `i_ext_off`, a posição que o MEM/WB registra decodificada e aplica o modo de extensão definido em `src/shared/ext_ram_consts.vhd`:

| Constante | Código (`i_ext_ram_op`) | Operação de alinhamento e extensão |
| :--- | :--- | :--- |
| `EXT_RAM_LW` | `"000"` | Palavra completa de 32 bits (`i_data`) |
| `EXT_RAM_LH` | `"001"` | Meia-palavra selecionada por `i_byte_offset(1)` com extensão de sinal |
| `EXT_RAM_LHU` | `"010"` | Meia-palavra selecionada por `i_byte_offset(1)` com extensão por zero |
| `EXT_RAM_LB` | `"011"` | Byte selecionado por `i_byte_offset(1 downto 0)` com extensão de sinal |
| `EXT_RAM_LBU` | `"100"` | Byte selecionado por `i_byte_offset(1 downto 0)` com extensão por zero |

Por fim, o multiplexador `inst_mux_wb` (`mux_2x1`) seleciona `o_wb_data` de acordo com `src/shared/wb_sel_consts.vhd`:

| Constante | Código (`i_wb_sel`) | Dado selecionado para escrita no banco de registradores |
| :--- | :--- | :--- |
| `WB_SEL_ALU` | `"0"` | `i_alu_out` (resultado da ULA, da unidade MulDiv ou leitura de CSR, e endereço de retorno de `JAL` e `JALR`) |
| `WB_SEL_RAM` | `"1"` | `wb_ram_extended` (dado de load formatado pelo `extender_ram`) |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
