# Registro de Instruções Retiradas (trace)

Este documento define o registro que o núcleo expõe para cada instrução retirada, no formato do RISC-V Formal Interface (RVFI), e o que dele não coincide com o log do Spike. O registro permite comparar o núcleo com o Spike, instrução a instrução, em simulação e sem placa.

## 1. Porta e Generic

O núcleo (`core`) tem o generic `has_trace` (padrão `false`) e a porta de saída `o_trace`, do tipo `trace_t` do pacote `trace_pkg` (`src/trace/trace_pkg.vhd`).

| Item | Regra |
| :--- | :--- |
| `has_trace = false` | `o_trace` vale `TRACE_NONE` (todos os campos em zero) em todo ciclo, o núcleo é o mesmo de antes e a porta não tem lógica nem registrador |
| `has_trace = true` | `o_trace` traz uma instrução retirada por ciclo, com `valid` em `'1'` (entra nos PRs seguintes da frente de depuração) |
| Retirada | Uma instrução só aparece uma vez, na ordem do programa, no ciclo em que sai do último estágio |

## 2. Leiaute do Registro

Os campos seguem a ordem e os nomes do RVFI. `XLEN` é 32 neste núcleo.

| Campo | Largura | Significado |
| :--- | :--- | :--- |
| `valid` | 1 | Há uma instrução retirada neste ciclo, e os demais campos só valem com ele em `'1'` |
| `order` | 64 | Número de ordem da instrução, de 0 em diante, sem salto |
| `insn` | 32 | Palavra da instrução, como foi buscada |
| `trap` | 1 | A instrução gerou uma exceção síncrona e não escreveu registrador nem memória |
| `halt` | 1 | Sempre zero, porque o núcleo não para |
| `intr` | 1 | A instrução é a primeira do tratador de uma interrupção ou de uma exceção |
| `mode` | 2 | Modo de privilégio, sempre 3 (modo máquina) |
| `ixl` | 2 | Largura de `XLEN`, sempre 1 (32 bits) |
| `rs1_addr` | 5 | Índice do primeiro registrador fonte, zero se a instrução não o lê |
| `rs2_addr` | 5 | Índice do segundo registrador fonte, zero se a instrução não o lê |
| `rs1_rdata` | `XLEN` | Valor do primeiro fonte, depois do adiantamento |
| `rs2_rdata` | `XLEN` | Valor do segundo fonte, depois do adiantamento |
| `rd_addr` | 5 | Índice do registrador escrito, zero se a instrução não escreve (inclusive com destino `x0`) |
| `rd_wdata` | `XLEN` | Valor escrito no destino, zero se `rd_addr` é zero |
| `pc_rdata` | `XLEN` | Endereço da instrução |
| `pc_wdata` | `XLEN` | Endereço da instrução seguinte na ordem de execução (o alvo de um desvio tomado, o vetor de uma exceção ou `mepc` num `MRET`) |
| `mem_addr` | `XLEN` | Endereço da palavra acessada, alinhado à palavra, zero sem acesso |
| `mem_rmask` | 4 | Bytes lidos da palavra em `mem_addr`, um bit por byte |
| `mem_wmask` | 4 | Bytes escritos da palavra em `mem_addr`, um bit por byte |
| `mem_rdata` | `XLEN` | Palavra lida em `mem_addr`, válida nos bytes de `mem_rmask` |
| `mem_wdata` | `XLEN` | Palavra escrita em `mem_addr`, válida nos bytes de `mem_wmask` |

Um acesso desalinhado que cruza a palavra (Zicclsm) aparece como um registro só, com `mem_addr` da primeira palavra, e a máscara e os dados ficam sem os bytes da palavra seguinte; o comparador usa o endereço de byte do Spike e o `mem_addr` mais o menor bit de máscara para conferir.

## 3. Mapa para o Spike (`--log-commits`)

O Spike escreve, por instrução retirada, o modo, o `pc`, a instrução, o registrador escrito com o valor e o acesso à memória com o endereço de byte e, nos stores, o dado.

| Spike | Campo do registro |
| :--- | :--- |
| Modo (`3`) | `mode` |
| `pc` | `pc_rdata` |
| Palavra da instrução | `insn` |
| Registrador escrito e valor (`x5 0x...`) | `rd_addr` e `rd_wdata` (o Spike não registra a escrita em `x0`, e aqui `rd_addr` é zero) |
| `mem 0x<endereço>` num load | `mem_addr` mais o deslocamento dado por `mem_rmask`, e `mem_rdata` |
| `mem 0x<endereço> 0x<dado>` num store | `mem_addr` mais o deslocamento dado por `mem_wmask`, e `mem_wdata` |
| Escrita de CSR (`c768_mstatus 0x...`) | Sem campo, o valor se confere pela leitura do CSR numa instrução seguinte |
| Sem equivalente | `order`, `valid`, `rs1_*`, `rs2_*`, `pc_wdata`, `halt`, `ixl` e `trap` |

## 4. O Que Não Bate com o Spike

| Diferença | Motivo | Como o comparador trata |
| :--- | :--- | :--- |
| `time`, `timeh` e `mtime` | O Spike avança o `mtime` pelo tempo do simulador, e o núcleo lê o `mtime` da plataforma ou o seu contador, então o valor lido diverge | Ignorar o valor lido (e o `rd_wdata` dependente dele) em `csrr` de `time` e `timeh` |
| `mcycle`, `cycle`, `mhpmcounter`, `hpmcounter` | Contam ciclos e eventos do hardware, que o Spike não modela | Ignorar o valor lido dos contadores de ciclo e de eventos |
| Interrupções assíncronas (`MTIP`, `MSIP`, `MEIP`) | A interrupção chega num ciclo do hardware e o Spike não a recebe no mesmo ponto do programa | Só comparar programas sem interrupção assíncrona, ou injetar a interrupção no Spike no mesmo `pc` |
| Exceções | O Spike não escreve linha para a instrução que gera a exceção (sem `-l`) e mostra o tratador em seguida | Tratar `trap = 1` como instrução sem linha no Spike e conferir `pc_wdata` contra o `pc` da linha seguinte |
| Falhas de acesso (`HAS_ACCESS_FAULTS`) | O mapa de memória do núcleo difere do do Spike, que tem o seu próprio | Rodar o Spike com o mesmo mapa ou evitar o acesso fora dele |
| Endereço de acesso | O Spike mostra o endereço de byte, e o registro dá a palavra e a máscara | Reconstruir o endereço de byte a partir de `mem_addr` e da máscara |

## 5. Estado do Registro

Neste PR só existem o tipo, a constante `TRACE_NONE`, o generic e a porta, que fica sempre em zero. A retirada em WB, os campos de registrador, de memória e de fluxo e o `trap` e o `intr` entram nos PRs seguintes da frente de depuração, sem mudar este leiaute.
