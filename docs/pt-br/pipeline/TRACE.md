# Registro de Instruções Retiradas (trace)

Este documento define o registro que o núcleo expõe para cada instrução retirada, no formato do RISC-V Formal Interface (RVFI), o arquivo que o testbench grava a partir dele e o que dele não coincide com o log do Spike. O registro permite comparar o núcleo com o Spike, instrução a instrução, em simulação e sem placa.

## 1. Porta e Generic

O núcleo (`core`) tem o generic `has_trace` (padrão `false`) e a porta de saída `o_trace`, do tipo `trace_t` do pacote `trace_pkg` (`src/trace/trace_pkg.vhd`).

| Item | Regra |
| :--- | :--- |
| `has_trace = false` | `o_trace` vale `TRACE_NONE` (todos os campos em zero) em todo ciclo, o núcleo é o mesmo de antes e a porta não tem lógica nem registrador |
| `has_trace = true` | `o_trace` traz uma instrução por ciclo, retirada com `valid` em `'1'` ou com exceção com `trap` em `'1'` (entra nos PRs seguintes da frente de depuração) |
| Retirada | `valid` em `'1'` coincide com o pulso `o_retire`, uma vez por instrução, na ordem do programa |
| Exceção | A instrução que gera uma exceção síncrona sai com `trap` em `'1'` e `valid` em `'0'`, em saída separada de `o_retire`, e só `insn` e `pc_rdata` valem |
| Contador `order` | Não existe no hardware: o testbench numera as linhas do arquivo da seção 3 |

## 2. Leiaute do Registro

Os campos seguem a ordem e os nomes do RVFI, sem o `order`, e a ordem da tabela é a ordem do `record` e das colunas do arquivo. `XLEN` é 32 neste núcleo, e a coluna Hex dá os dígitos hexadecimais da coluna do arquivo.

| # | Campo | Largura | Hex | Significado |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `valid` | 1 | 1 | Há uma instrução retirada neste ciclo, a mesma de `o_retire`, e os demais campos só valem com ele em `'1'` |
| 2 | `insn` | 32 | 8 | Palavra da instrução, como foi buscada |
| 3 | `trap` | 1 | 1 | A instrução gerou uma exceção síncrona e não escreveu registrador nem memória, e sai com `valid` em `'0'` |
| 4 | `halt` | 1 | 1 | Sempre zero, porque o núcleo não para |
| 5 | `intr` | 1 | 1 | A instrução é a primeira do tratador de uma interrupção ou de uma exceção |
| 6 | `mode` | 2 | 1 | Modo de privilégio, sempre 3 (modo máquina) |
| 7 | `ixl` | 2 | 1 | Largura de `XLEN`, sempre 1 (32 bits) |
| 8 | `rs1_addr` | 5 | 2 | Índice do primeiro registrador fonte, zero se a instrução não o lê |
| 9 | `rs2_addr` | 5 | 2 | Índice do segundo registrador fonte, zero se a instrução não o lê |
| 10 | `rs1_rdata` | `XLEN` | 8 | Valor do primeiro fonte, depois do adiantamento |
| 11 | `rs2_rdata` | `XLEN` | 8 | Valor do segundo fonte, depois do adiantamento |
| 12 | `rd_addr` | 5 | 2 | Índice do registrador escrito, zero se a instrução não escreve (inclusive com destino `x0`) |
| 13 | `rd_wdata` | `XLEN` | 8 | Valor escrito no destino, zero se `rd_addr` é zero |
| 14 | `pc_rdata` | `XLEN` | 8 | Endereço da instrução |
| 15 | `pc_wdata` | `XLEN` | 8 | Endereço da instrução seguinte na ordem de execução (o alvo de um desvio tomado, o vetor de uma exceção ou `mepc` num `MRET`) |
| 16 | `mem_addr` | `XLEN` | 8 | Endereço efetivo do acesso, em bytes e sem alinhar, zero sem acesso |
| 17 | `mem_rmask` | 4 | 1 | Bytes lidos da palavra que contém `mem_addr`, um bit por byte |
| 18 | `mem_wmask` | 4 | 1 | Bytes escritos da palavra que contém `mem_addr`, um bit por byte |
| 19 | `mem_rdata` | `XLEN` | 8 | Palavra lida que contém `mem_addr`, válida nos bytes de `mem_rmask` |
| 20 | `mem_wdata` | `XLEN` | 8 | Palavra escrita que contém `mem_addr`, válida nos bytes de `mem_wmask` |

O conversor do comparador deriva o tamanho e o valor do acesso das máscaras: o tamanho é o número de bits em `'1'` da máscara, e o valor é o da palavra deslocado pelo menor bit da máscara. Um acesso desalinhado que cruza a palavra (Zicclsm) aparece como um registro só, com `mem_addr` do primeiro byte, e a máscara e os dados cobrem só a primeira palavra; o PR que grava o registro da memória fixa como os bytes da palavra seguinte entram.

## 3. Arquivo do Testbench

O testbench cocotb grava o registro num arquivo de texto, e o gravador entra no PR 4 da frente de depuração (este PR só fixa o contrato).

| Item | Regra |
| :--- | :--- |
| Linhas | Uma por ciclo com `valid` ou `trap` em `'1'`, na ordem em que saem |
| Colunas | Separadas por um espaço, a primeira é o `order` e as outras 20 são os campos da seção 2, na ordem da tabela |
| `order` | Contador de linhas do testbench, de 0 em diante, em 16 dígitos hexadecimais |
| Números | Hexadecimal em minúsculas, sem prefixo `0x`, preenchido com zeros à esquerda até os dígitos da coluna Hex da seção 2 |
| Exemplo | `0000000000000000 1 00500093 0 0 0 3 1 00 00 00000000 00000000 01 00000005 00000000 00000004 00000000 0 0 00000000 00000000` |

## 4. Mapa para o Spike (`--log-commits`)

O Spike escreve, por instrução retirada, o modo, o `pc`, a instrução, o registrador escrito com o valor e o acesso à memória com o endereço de byte e, nos stores, o dado.

| Spike | Campo do registro |
| :--- | :--- |
| Modo (`3`) | `mode` |
| `pc` | `pc_rdata` |
| Palavra da instrução | `insn` |
| Registrador escrito e valor (`x5 0x...`) | `rd_addr` e `rd_wdata` (o Spike não registra a escrita em `x0`, e aqui `rd_addr` é zero) |
| `mem 0x<endereço>` num load | `mem_addr`, o tamanho de `mem_rmask` e o valor em `mem_rdata` |
| `mem 0x<endereço> 0x<dado>` num store | `mem_addr`, o tamanho de `mem_wmask` e o valor em `mem_wdata` |
| Escrita de CSR (`c768_mstatus 0x...`) | Sem campo, o valor se confere pela leitura do CSR numa instrução seguinte |
| Sem equivalente | `valid`, `rs1_*`, `rs2_*`, `pc_wdata`, `halt`, `ixl` e `trap` |

## 5. O Que Não Bate com o Spike

| Diferença | Motivo | Como o comparador trata |
| :--- | :--- | :--- |
| `time`, `timeh` e `mtime` | O Spike avança o `mtime` pelo tempo do simulador, e o núcleo lê o `mtime` da plataforma ou o seu contador, então o valor lido diverge | Ignorar o valor lido (e o `rd_wdata` dependente dele) em `csrr` de `time` e `timeh` |
| `mcycle`, `cycle`, `mhpmcounter`, `hpmcounter` | Contam ciclos e eventos do hardware, que o Spike não modela | Ignorar o valor lido dos contadores de ciclo e de eventos |
| Interrupções assíncronas (`MTIP`, `MSIP`, `MEIP`) | A interrupção chega num ciclo do hardware e o Spike não a recebe no mesmo ponto do programa | Só comparar programas sem interrupção assíncrona, ou injetar a interrupção no Spike no mesmo `pc` |
| Exceções | O Spike não escreve linha para a instrução que gera a exceção (sem `-l`) e mostra o tratador em seguida | Tratar `trap = 1` como instrução sem linha no Spike e conferir `pc_wdata` contra o `pc` da linha seguinte |
| Falhas de acesso (`HAS_ACCESS_FAULTS`) | O mapa de memória do núcleo difere do do Spike, que tem o seu próprio | Rodar o Spike com o mesmo mapa ou evitar o acesso fora dele |

## 6. Caminho dos Dados até WB

Com `has_trace` em `true`, o núcleo instancia a entidade `trace_pipe` (`src/trace/trace_pipe.vhd`), que leva os dados de cada instrução em paralelo ao pipeline, de ID até WB. Ela tem um estágio por registrador de barreira (ID/EX, EX/MEM e MEM/WB) e usa a habilitação de cada um deles, então o dado na saída é o da instrução que o registrador MEM/WB guarda. A validade não passa pela entidade, e é a do pipeline (`memwb_valid`). Com `has_trace` em `false` a entidade não existe e o núcleo é o mesmo de antes.

| Dado | Origem | Estágio em que entra |
| :--- | :--- | :--- |
| `insn` | Saída do registrador IF/ID | ID/EX |
| `pc_rdata` | `pc` da instrução, saída do registrador IF/ID | ID/EX |
| `rs1_addr`, `rs2_addr` | Índices que o estágio ID extrai da instrução | ID/EX |
| `rs1_rdata`, `rs2_rdata` | Valores depois do adiantamento, os operandos que a instrução usa em EX | EX/MEM |
| `pc_next` | Alvo do desvio ou do salto tomado, ou `pc + 4` | EX/MEM |
| `mem_addr` | Endereço efetivo, a soma do somador da ULA, em bytes e sem alinhar | EX/MEM |
| `mem_wdata`, `mem_wmask` | Dado alinhado e máscara de bytes do store | EX/MEM |

O tipo `trace_wb_t` do `trace_pkg` reúne esses dados, e eles ainda não formam o registro da seção 2: os campos que dependem da instrução (zerar um registrador fonte que ela não lê, `rd_wdata`, as máscaras de load, o vetor de uma exceção e o `mepc` de um `MRET` em `pc_wdata`) entram com o registro.

## 7. Estado do Registro

A porta `o_trace` continua em zero. Existem o tipo, a constante `TRACE_NONE`, o generic, a porta e o caminho dos dados até WB. A retirada em WB, os campos de registrador, de memória e de fluxo, o `trap`, o `intr` e o gravador do arquivo entram nos PRs seguintes da frente de depuração, sem mudar o leiaute da seção 2.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
