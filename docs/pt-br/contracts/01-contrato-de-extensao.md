# 1. Contrato de Extensão do Pipeline RV32

## 1. Escopo do Contrato

A especificação RISC-V define a semântica arquitetural de cada instrução (opcodes, campos `funct3`/`funct7` e efeito nos registradores). O contrato de extensão define como o hardware de uma extensão (`M/`, `Zicsr/`, `Zifencei/`) se conecta aos estágios do pipeline (`core/`) sem acoplar a lógica base (`src/shared/` e `src/I-E/`) aos detalhes internos de cada extensão.

Cada extensão reside em sua própria pasta e é habilitada por uma constante booleana do `config_pkg` (`ISA_M`, `ISA_ZMMUL`, `ISA_ZICSR`, `ISA_ZIFENCEI`, `ISA_ZICOND`, `ISA_ZIMOP`, `ISA_ZIHINTNTL`, `ISA_ZIHINTPAUSE`, `MEM_L1D`, entre outras). Quando a constante correspondente vale `false`, as instruções que só aquela extensão define são encodings ilegais (causa 2 com Zicsr; sem Zicsr, seção 5 do [contrato 2](02-barramento-e-memoria.md)). As dicas de `Zihintntl` e `Zihintpause` são instruções do RV32I e continuam sem efeito.

Os estágios instanciam as unidades de cada extensão diretamente por `entity work`, sem declaração `component`. Por isso todo perfil analisa os arquivos de todas as extensões, e a constante em `false` retira a unidade da elaboração.

## 2. Regras de Integração no Pipeline

### 2.1. Decodificação no Estágio ID

O estágio ID instancia um único bloco, o decodificador mestre `decode_hub`, que não decodifica nada: ele instancia a unidade de controle base (só RV32I) e um decodificador por unidade de execução de cada extensão habilitada, e junta o que eles devolvem.

```text
stage_id
  decode_hub
    control_unit          RV32I, sempre presente
    m_decode              M ou Zmmul
    zicond_decode         Zicond
    zimop_decode          Zimop
    csr_decode            Zicsr
    fencei_decode         Zifencei
    zihintntl_decode      Zihintntl
    zihintpause_decode    Zihintpause
    zba_decode            Zba
    zbb_decode            Zbb
    zbs_decode            Zbs
    zbkb_decode           Zbkb
    zbc_decode            Zbc
    zbkx_decode           Zbkx
```

Todo decodificador devolve o mesmo record, `decode_t`, do pacote `decode_pkg`:

| Campo | O que diz |
| :--- | :--- |
| `claim` | A instrução é deste decodificador |
| `hint` | Dica que executa como `NOP`, sem escrever registrador |
| `unit` | Unidade de execução, um bit por unidade (ULA, multiplicação e divisão, CSR, condicionais zero, sincronização de instruções) |
| `set_op`, `op` | A operação substitui a que a unidade de controle base escolheu |
| `set_opcode`, `opcode` | O opcode que os estágios seguintes veem |
| `uses_rd`, `uses_rs1`, `uses_rs2` | Campos da instrução que são registradores |
| `we_rd` | A instrução escreve `rd` |
| `sel_pc_rs1` | O primeiro operando é `rs1` |
| `hold_rs1` | A detecção de hazard espera o load em `rs1` mesmo sem a instrução o ler |

| Extensão | Decodificador | Condição de reivindicação | O que o record traz |
| :--- | :--- | :--- | :--- |
| `M` | `src/M/m_decode.vhd` | `opcode = OPCODE_OP` e `funct7 = FUNCT7_MULDIV` | Unidade de multiplicação e divisão, lê `rs1` e `rs2`, escreve `rd` |
| `Zicond` | `src/Zicond/zicond_decode.vhd` | `opcode = OPCODE_OP`, `funct7 = FUNCT7_ZICOND` e `funct3` igual a `"101"` ou `"111"` | Unidade de condicionais zero, o código da instrução em `op`, lê `rs1` e `rs2`, escreve `rd` |
| `Zicsr` | `src/Zicsr/csr_decode.vhd` | `opcode = OPCODE_SYSTEM` e `funct3` diferente de `"000"` e `"100"` | Unidade de CSR, escreve `rd`, lê `rs1` quando `funct3(2) = '0'` |
| `Zimop` | `src/Zimop/zimop_decode.vhd` | `opcode = OPCODE_SYSTEM`, `funct3 = "100"` e os campos fixos de `mop.r.n` e `mop.rr.n` (ver [Zimop](../ISA/Zimop/instructions.md)) | Unidade ULA, operação `ALU_BGEU` (resultado zero), opcode `OPCODE_OP_IMM`, escreve `rd` |
| `Zifencei` | `src/Zifencei/fencei_decode.vhd` | `opcode = OPCODE_MISC_MEM` e `funct3 = FUNCT3_FENCE_I` | Unidade de sincronização de instruções |
| `Zihintntl` | `src/Zihintntl/zihintntl_decode.vhd` | `add x0, x0, x2` a `x5` (ver [Zihintntl](../ISA/Zihintntl/instructions.md)) | Só `hint` |
| `Zihintpause` | `src/Zihintpause/zihintpause_decode.vhd` | A palavra `0x0100000F` (ver [Zihintpause](../ISA/Zihintpause/instructions.md)) | Só `hint` |
| `Zba` | `src/Zba/zba_decode.vhd` | `opcode = OPCODE_OP`, `funct7 = 0010000` | Unidade própria da extensão, com um código em `op` |
| `Zbb` | `src/Zbb/zbb_decode.vhd` | `clz`, `ctz`, `cpop`, `sext.b`, `sext.h`, `zext.h`, `orc.b`, `min`, `max` | Unidade própria da extensão, com um código em `op` |
| `Zbs` | `src/Zbs/zbs_decode.vhd` | `bclr`, `bext`, `binv`, `bset` | Unidade própria da extensão, com um código em `op` |
| `Zbkb` | `src/Zbkb/zbkb_decode.vhd` | `andn`, `orn`, `xnor`, `rol`, `ror`, `rori`, `rev8`, `brev8`, `pack`, `packh`, `zip`, `unzip` | Unidade própria da extensão, com um código em `op` |
| `Zbc` | `src/Zbc/zbc_decode.vhd` | `opcode = OPCODE_OP`, `funct7 = 0000101`, `funct3 = 001` a `011` | Unidade própria da extensão, com um código em `op` |
| `Zbkx` | `src/Zbkx/zbkx_decode.vhd` | `opcode = OPCODE_OP`, `funct7 = 0010100` | Unidade própria da extensão, com um código em `op` |

Regras da junção:

1. Os records das extensões juntam-se por OU, então um decodificador sem `claim` e sem `hint` devolve o record inteiro em zero.
2. Uma instrução que ninguém reivindica é ilegal. A exceção é a classe `SYSTEM`, que a `trap_unit` julga.
3. A mesma instrução nunca tem dois donos. O estágio ID confere com um `assert` a cada ciclo, e a prova formal do `decode_hub` confere todas as palavras de 32 bits.
4. Uma dica é uma codificação do RV32I, que continua sendo da unidade de controle base.

Uma extensão nova entra com o seu decodificador e uma instância no `decode_hub`, sem editar o estágio ID.

### 2.2. Efeitos Permitidos no Pipeline

O record do decodificador segue pelo pipeline: a detecção de hazard usa os campos de leitura de registradores, e o registrador `reg_id_ex` leva o campo `unit` até o estágio EX. O `stage_ex` diz ao topo, por unidade de execução, o que ela pede ao pipeline, e `src/core/core.vhd` junta os bits sem citar extensão:

1. **Parada do pipeline inteiro (`o_unit_hold`):** a multiplicação e divisão em andamento, a instrução CSR que espera a leitura registrada, a operação lenta de bits (`clz`, `ctz`, `cpop` e as da Zbc, um ciclo a mais, no bit da unidade dela) e o desvio que espera a condição registrada (bit da ULA). O `mis_stall` do Zicclsm, que é do estágio MEM, soma-se à parada.
2. **Retenção da instrução em EX (`o_unit_drain`):** os estágios anteriores param e MEM esvazia, como no `FENCE.I` que aguarda o flush da cache de dados.
3. **Descarte das instruções de trás (`o_unit_flush`):** esvazia `reg_if_id` e `reg_id_ex` e redireciona o PC para `o_redirect_pc`, como no `FENCE.I` concluído.

O retorno de exceção (`o_mret_take`) e a tomada de exceção ou interrupção (`o_trap_take`) são do modo máquina e têm sinais próprios. Os dois esvaziam `reg_if_id` e `reg_id_ex` e redirecionam o PC, e a exceção também aplica flush em `reg_ex_mem`, para que a instrução faltante não altere registradores nem memória.

### 2.3. Caminho de Resultado e Forwarding

No estágio EX (`src/core/stage_ex.vhd`), o campo `unit` escolhe o resultado: o da ULA ou o da unidade de multiplicação e divisão, do banco de CSRs ou dos condicionais zero ou o das unidades de manipulação de bits (juntas em `src/core/bitmanip_ex.vhd`), que se juntam em `o_final_result`. `JAL` e `JALR` entregam `PC + 4`. Dessa forma, o resultado atravessa `reg_ex_mem` e `reg_mem_wb` e é atendido pela malha de adiantamento (`forwarding_unit`) sem caminhos especiais no banco de registradores.

## 3. Especificação por Extensão

### 3.1. Extensão M (`src/M/multdiv.vhd`)

A unidade `multdiv` encapsula o multiplicador escolhido pelo generic `mul_impl` (`dsp_multiplier_rv32`, `booth_multiplier_rv32` ou `tree_multiplier`), o `iterative_divider` e a lógica de controle de partida e retenção. Os generics `mul_impl`, `mul_radix`, `mul_stages` e `div_radix` recebem no `stage_ex` as constantes `MUL_IMPL`, `MUL_RADIX`, `MUL_STAGES` e `DIV_RADIX`, e uma combinação inválida interrompe a elaboração. Os multiplicadores têm as mesmas portas, operandos com sinal de `data_width` + 1 bits, o produto em duas metades e os pulsos de início, abortar e término:

| Porta de `multdiv` | Direção | Comportamento |
| :--- | :--- | :--- |
| `i_clk`, `i_rst` | `in` | Relógio principal e reset ativo em `'1'` |
| `i_valid`, `i_is_muldiv` | `in` | Indicam instrução válida da extensão M presente no estágio EX |
| `i_funct3` | `in` | Seleciona a operação (`MUL`, `MULH`, `MULHSU`, `MULHU`, `DIV`, `DIVU`, `REM`, `REMU`) e é registrado internamente no início do cálculo |
| `i_a`, `i_b` | `in` | Operandos `rs1` e `rs2` já resolvidos pelas multiplexações de forwarding |
| `o_result` | `out` | Resultado de 32 bits registrado na borda em que `o_done = '1'` |
| `o_busy` | `out` | Sobe combinacionalmente no próprio ciclo de partida (*eager stall*) e permanece em `'1'` durante os ciclos de iteração |
| `o_done` | `out` | Pulso de 1 ciclo ao término do cálculo |
| `o_stall` | `out` | Ativo enquanto `o_busy = '1'` ou `o_done = '1'`, mantendo o pipeline retido até a captura de `o_result` |
| `o_fused` | `out` | Pulso de 1 ciclo no término de uma operação fundida com a anterior (resultado do par vem do registro de `muldiv_fusion`, sem repetir o cálculo) |

### 3.2. Extensão Zicsr e Exceções (`src/Zicsr/csr_file.vhd` e `src/Zicsr/trap_unit.vhd`)

O perfil `rv32im_zicsr` habilita `ISA_ZICSR = true`. O banco de CSRs e a unidade de traps operam no estágio EX:

| Aspecto | Especificação |
| :--- | :--- |
| Leitura de CSR | Registrada: toda instrução CSR espera um ciclo em EX (bit de CSR de `o_unit_hold`), e `o_rdata` retorna o valor anterior à escrita da instrução |
| Escrita em CSR | Efetivada na borda de subida quando `i_commit = i_unit(UNIT_CSR) and i_valid and i_pipe_run = '1'` sem exceção ativa; `CSRRW`/`CSRRWI` sempre escrevem, enquanto `CSRRS`/`CSRRC` e suas formas imediatas só escrevem se `i_src_zero = '0'` |
| Operando de escrita | `ex_fwd_rs1_val` para instruções por registrador (`i_funct3(2) = '0'`) ou o índice `i_rs1_idx` estendido com zero para 32 bits nas formas imediatas (`i_funct3(2) = '1'`) |
| Hazard load-use | A unidade de controle base liga `hold_rs1` em todo `SYSTEM`, inserindo ciclos de stall quando ele é precedido por um load para o registrador nos bits de `rs1` |
| Acesso ilegal | `csr_file` asserta `o_illegal = '1'` para endereços CSR não implementados ou tentativas de escrita efetiva em CSRs somente leitura (`i_addr[11:10] = "11"`) |
| `misa` | Lê RV32I, mais a extensão M (bit 12) quando `ISA_M = true`; a Zmmul não tem bit próprio; escritas são ignoradas |
| Interrupções | Com `PRIV_M_INTERRUPTS = true`, `mip` espelha as portas `i_irq_software`, `i_irq_timer` e `i_irq_external`, `mie` guarda os bits 3, 7 e 11 e a `trap_unit` toma a interrupção de maior prioridade (externa, software, timer) sobre a instrução em EX quando `mstatus.MIE`, o bit de `mie` e o de `mip` valem `1` (ver [Zicsr](../ISA/Zicsr/description.md)); sem a constante, `mie` e `mip` leem zero e ignoram escritas |
| Não implementados | Os contadores `cycle`, `time` e `instret` existem só com `ISA_ZICNTR = true`, e sem ele o acesso é um acesso CSR ilegal |

Exceções síncronas detectadas por `trap_unit` (no máximo uma por instrução, com prioridade de cima para baixo). As causas 4 e 6 saem da instância do estágio MEM quando `ISA_ZICSR = true`, um ciclo depois das demais, e valem sobre a instrução que está em EX. A `control_unit` sinaliza um encoding indefinido no estágio ID, o `m_decode` retira o sinal das instruções M, e o sinal chega a EX pelo `reg_id_ex`. Sem `ISA_ZICSR` não há unidade de traps, e um encoding indefinido executa como `NOP`:

| Código (`o_cause`) | Exceção | Valor gravado em `mtval` (`o_tval`) |
| ---: | :--- | :--- |
| `0` | Endereço-alvo de branch ou salto tomado com bits `[1:0] /= "00"` | Endereço-alvo desalinhado (`i_cf_target`) |
| `2` | Instrução `SYSTEM` não suportada (`funct3 = "100"`, `SRET`, `SFENCE.VMA`, ou `ECALL`/`EBREAK`/`MRET`/`WFI` com `rd /= x0` ou `rs1 /= x0`), acesso CSR ilegal (`i_csr_illegal = '1'`) ou qualquer encoding que o RV32IM não define (`i_illegal = '1'`: opcode reservado, `funct3` ou `funct7` inválido, tudo zero, tudo um, encoding comprimido ou `FENCE.I` com `ISA_ZIFENCEI = false`) | `0x00000000` |
| `3` | Breakpoint (`EBREAK`, `imm12 = 0x001`) | `0x00000000` |
| `4` | Endereço efetivo de Load desalinhado que o hardware não executa: fora da memória principal (Memória de boot e memória de instruções direta), com as duas palavras em regiões diferentes (por exemplo, o fim da memória de dados e a faixa acima dela), ou qualquer load desalinhado com `ISA_ZICCLSM = false` | Endereço efetivo (`i_ea`) |
| `6` | Endereço efetivo de Store desalinhado que o hardware não executa, nas mesmas condições da causa 4 | Endereço efetivo (`i_ea`) |
| `11` | Chamada de ambiente do modo máquina (`ECALL`, `imm12 = 0x000`) | `0x00000000` |

Ao tomar uma interrupção (`o_take = '1'` e `o_irq = '1'`), `o_cause` traz o `mcause` da interrupção (bit 31 em `1`), `o_tval` vale zero, `mepc` recebe o PC da instrução em EX, que é abortada e refeita no retorno, e o PC salta para `mtvec` (ou para `BASE + 4 x causa`, no modo vetorado). A interrupção tem prioridade sobre qualquer exceção e sobre o `MRET`, e não aborta `FENCE.I`.

Ao tomar uma exceção (`o_take = '1'`), `mepc` recebe o PC da instrução, `mcause` recebe `o_cause`, `mtval` recebe `o_tval`, `mstatus.MPIE` recebe `mstatus.MIE`, `mstatus.MIE` é zerado e o PC salta para `mtvec`. Na instrução `MRET` (`0x30200073`), `mstatus.MIE` restaura `mstatus.MPIE`, `mstatus.MPIE` recebe `'1'` e o PC salta para `mepc`. A instrução `WFI` (`0x10500073`) executa como `NOP`.

Registradores CSR implementados no modo máquina:

| Endereço | Nome | Acesso | Valor de Reset | Máscara / Campos implementados |
| :--- | :--- | :--- | :--- | :--- |
| `0x300` | `mstatus` | Leitura e escrita | `0x00001800` | `MPP` (bits `[12:11]`) fixo em `"11"`; bits `MIE` (bit 3) e `MPIE` (bit 7) graváveis |
| `0x301` | `misa` | Somente leitura | `0x40000100` | RV32 (`MXL = 1`) com a extensão `I`; `ISA_M` soma o bit 12 (`0x40001100`); com `RVE` verdadeiro a base é a `E` (`0x40000010`, ou `0x40001010` com `M`) |
| `0x304`, `0x344` | `mie`, `mip` | `mie` RW, `mip` RO | `0x00000000` | Com `PRIV_M_INTERRUPTS`, bits 3, 7 e 11 (`mie` grava, `mip` espelha as linhas); os demais fixos em zero. Sem a constante, todos fixos em zero |
| `0x305` | `mtvec` | Leitura e escrita | `0x00000000` | `BASE` nos bits `[31:2]` e `MODE` no bit 0, que só grava com `PRIV_M_INTERRUPTS` (vetorado); o bit 1 é fixo em `0`. No modo vetorado os bits `[5:2]` de `BASE` leem zero |
| `0x723` a `0x73F` | `mhpmevent3h` a `mhpmevent31h` | Leitura e escrita | `0x00000000` | Só com `ISA_SSCOFPMF`: `OF` (bit 31) e `MINH` (bit 30) do contador de mesmo índice; sem a constante o endereço é inexistente. O bit 13 de `mie` e de `mip` é `LCOFIE` e `LCOFIP` ([Sscofpmf](../ISA/Sscofpmf/description.md)) |
| `0x320` | `mcountinhibit` | Leitura e escrita | `0x00000000` | `CY` (bit 0) e `IR` (bit 2) graváveis; os bits de 3 a 31 são do Zihpm e leem zero sem ele |
| `0xB00`, `0xB02`, `0xB80`, `0xB82` | `mcycle`, `minstret`, `mcycleh`, `minstreth` | Leitura e escrita | `0x00000000` | 64 bits, com ou sem o Zicntr |
| `0x323` a `0x33F`, `0xB03` a `0xB1F`, `0xB83` a `0xB9F` | `mhpmevent3` a `mhpmevent31`, `mhpmcounter3` a `mhpmcounter31` e as metades altas | Leitura e escrita | `0x00000000` | Fixos em zero sem o Zihpm ([Zihpm](../ISA/Zihpm/description.md)) |
| `0x310` | `mstatush` | Leitura e escrita | `0x00000000` | Todos os bits fixos em zero |
| `0x340`, `0x342`, `0x343` | `mscratch`, `mcause`, `mtval` | Leitura e escrita | `0x00000000` | 32 bits completos |
| `0x341` | `mepc` | Leitura e escrita | `0x00000000` | Bits `[1:0]` fixos em `"00"` |
| `0xF11`..`0xF15` | `mvendorid`, `marchid`, `mimpid`, `mhartid`, `mconfigptr` | Somente leitura | `0x00000000` | Lidos constantemente como zero |

### 3.3. Extensão Zifencei (`src/Zifencei/fencei_unit.vhd`)

O perfil `rv32im_zicsr_zifencei` habilita `ISA_ZIFENCEI = true`:

| Aspecto | Comportamento |
| :--- | :--- |
| Busca de instruções em região atendida pelo barramento (memória de instruções com `MEM_INSTR_ON_BUS`, de dados com `MEM_DATA_ON_BUS` ou fora das três regiões) | O estágio IF asserta `o_ic_sel = '1'` e lê `i_ic_data`. Enquanto `i_ic_ready = '0'`, o PC volta a buscar o mesmo endereço e `o_instr_valid = '0'` injeta bolhas em `reg_if_id`, enquanto EX, MEM e WB continuam avançando |
| Execução de `FENCE.I` sem D-cache (`MEM_L1D = false`) | Quando `FENCE.I` está válida em EX e `i_base_run = '1'`, `o_take` pulsa por 1 ciclo, acionando `o_ic_inval = '1'`, limpando `IF/ID` e `ID/EX` e redirecionando o PC para $\text{PC} + 4$ |
| Execução de `FENCE.I` com D-cache write-back (`MEM_L1D = true`) | A unidade retém a instrução em EX por um ciclo, para que os stores anteriores deixem MEM e cheguem à cache, emite um pulso em `o_dc_flush` (`o_flush_req`) e mantém `o_busy = '1'` (congelando PC, `IF/ID` e `ID/EX` e injetando bolhas em `EX/MEM`) até receber `i_dc_done = '1'`, que a cache pode levantar no próprio ciclo do pulso em `o_dc_flush` ou em qualquer ciclo depois, momento em que pulsa `o_take = '1'` e invalida a I-cache |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
