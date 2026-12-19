# Registro de Instruções Retiradas (trace)

Este documento define o registro que o núcleo expõe para cada instrução retirada, no formato do RISC-V Formal Interface (RVFI), o arquivo que o testbench grava a partir dele e o que dele não coincide com o log do Spike. O registro permite comparar o núcleo com o Spike, instrução a instrução, em simulação e sem placa.

## 1. Porta e Generic

O núcleo (`core`) tem o generic `rvfi_trace` (padrão `false`) e a porta de saída `o_trace`, do tipo `trace_t` do pacote `trace_pkg` (`src/trace/trace_pkg.vhd`).

| Item | Regra |
| :--- | :--- |
| `rvfi_trace = false` | `o_trace` vale `TRACE_NONE` (todos os campos em zero) em todo ciclo, a porta não gera lógica nem registrador |
| `rvfi_trace = true` | `o_trace` traz no máximo uma instrução por ciclo, a que está em WB, retirada com `valid` em `'1'` ou com exceção com `trap` em `'1'` |
| Retirada | `valid` em `'1'` no primeiro ciclo da instrução em WB, uma vez por instrução e na ordem do programa, alguns ciclos depois do pulso `o_retire` dela. O `o_retire` pulsa em EX e por isso também conta a instrução que depois gera uma exceção em MEM, que sai com `trap` |
| Exceção | A instrução que gera uma exceção síncrona sai com `trap` em `'1'` e `valid` em `'0'`, e só `insn`, `pc_rdata`, `pc_wdata`, `intr`, `mode` e `ixl` valem. A instrução interrompida não sai no registro, porque é executada de novo |
| Contador `order` | Não existe no hardware: o testbench numera as linhas do arquivo da seção 3 |

## 2. Leiaute do Registro

Os campos seguem a ordem e os nomes do RVFI, sem o `order`, e a ordem da tabela é a ordem do `record` e das colunas do arquivo. `XLEN` é 32 neste núcleo, e a coluna Hex dá os dígitos hexadecimais da coluna do arquivo.

| # | Campo | Largura | Hex | Significado |
| :--- | :--- | :--- | :--- | :--- |
| 1 | `valid` | 1 | 1 | Há uma instrução retirada neste ciclo. Sem ele e sem `trap`, todos os campos valem zero |
| 2 | `insn` | 32 | 8 | Palavra da instrução, como foi buscada |
| 3 | `trap` | 1 | 1 | A instrução gerou uma exceção síncrona e não escreveu registrador nem memória, e sai com `valid` em `'0'` |
| 4 | `halt` | 1 | 1 | Sempre zero, porque o núcleo não para |
| 5 | `intr` | 1 | 1 | A instrução é a primeira do tratador de uma interrupção ou de uma exceção (só com Zicsr, que dá o tratador) |
| 6 | `mode` | 2 | 1 | Modo de privilégio, 3 no modo máquina e 0 no modo usuário |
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
| 17 | `mem_rmask` | 4 | 1 | Bytes lidos, um bit por byte (seção 2.1) |
| 18 | `mem_wmask` | 4 | 1 | Bytes escritos, um bit por byte (seção 2.1) |
| 19 | `mem_rdata` | `XLEN` | 8 | Dado lido, válido nos bytes de `mem_rmask` e zero nos outros |
| 20 | `mem_wdata` | `XLEN` | 8 | Dado escrito, válido nos bytes de `mem_wmask` |

Com `ISA_ZILSD`, `rs2_rdata`, `rd_wdata`, `mem_rdata` e `mem_wdata` têm 64 bits (16 dígitos) e `mem_rmask` e `mem_wmask` têm 8 bits (2 dígitos). Um `ld` ou `sd` sai num registro só: `mem_addr` é o menor dos dois endereços, a máscara é `0xff`, o valor do registrador ímpar fica na metade alta, e `rd_addr` (ou `rs2_addr`) é o registrador par. Sem a extensão as larguras são as da tabela.

### 2.1. Máscara e Dado do Acesso

| Acesso | Bit 0 da máscara | Dado |
| :--- | :--- | :--- |
| Cabe numa palavra, alinhado ou não | Byte de menor endereço da palavra que contém `mem_addr` | A palavra, com cada byte na sua posição |
| Cruza o limite da palavra (Zicclsm) | Byte de `mem_addr` | O valor acessado, a partir do bit 0 |

Nos dois casos o conversor do comparador deriva o tamanho e o valor do acesso do mesmo modo: o tamanho é o número de bits em `'1'` da máscara, e o valor é o do dado deslocado pelo menor bit da máscara. O acesso que cruza a palavra sai num registro só, com a máscara `0x3` ou `0xf`, e o dado de um store que cruza vem do valor de `rs2`.

### 2.2. Interrupção e Exceção na Sequência

| Evento | O que o registro mostra |
| :--- | :--- |
| Exceção | Um registro com `trap`, com o vetor em `pc_wdata`, seguido do primeiro registro do tratador com `intr`. Sem Zicsr não há tratador, e `pc_wdata` traz o endereço que segue a instrução |
| Interrupção | Nenhum registro da instrução interrompida. O primeiro registro do tratador tem `intr`, e o `pc_wdata` do registro anterior é o endereço de retorno (`mepc`), diferente do `pc_rdata` do tratador |

## 3. Arquivo do Testbench

O testbench cocotb grava o registro num arquivo de texto, com o gravador de `tests/python/utils/rvfi.py`.

| Item | Regra |
| :--- | :--- |
| Linhas | Uma por ciclo com `valid` ou `trap` em `'1'`, na ordem em que saem |
| Colunas | Separadas por um espaço, a primeira é o `order` e as outras 20 são os campos da seção 2, na ordem da tabela |
| `order` | Contador de linhas do testbench, de 0 em diante, em 16 dígitos hexadecimais |
| Números | Hexadecimal em minúsculas, sem prefixo `0x`, preenchido com zeros à esquerda até os dígitos da coluna Hex da seção 2 |
| Exemplo | `0000000000000000 1 00500093 0 0 0 3 1 00 00 00000000 00000000 01 00000005 00000000 00000004 00000000 0 0 00000000 00000000` |

### 3.1. Como Gravar

O gravador observa a porta `o_trace` enquanto o programa roda e escreve o arquivo no fim. O núcleo precisa de `rvfi_trace` em `true` (parâmetro da entrada em `tests/python/tests.json`).

```python
recorder = TraceRecorder(dut)
await run_program(dut, program, boot_fetch=True, drain=DRAIN_CYCLES)
write_trace(Path("hw.trace"), recorder.stop())
```

A opção `boot_fetch` entrega a instrução do endereço 0 ainda no reset, sem a qual o arquivo começa com a exceção de uma palavra zero. A opção `drain` deixa as instruções que estão no pipeline no fim do programa chegarem ao arquivo.

### 3.2. Como Comparar com o Spike

1. Montar o programa num ELF que rode nos dois lados, num endereço que o Spike aceite como memória (os endereços abaixo de `0x1000` são dele).
2. Rodar o ELF no Spike, com o mapa de memória do núcleo, gravando o log de commits.
3. Rodar o mesmo binário no testbench e gravar o arquivo, começando no endereço de entrada do ELF.
4. Comparar os dois.

```bash
spike --isa=rv32im_zicsr_zicclsm -m0x2000:0x6000,0x8000:0x8000 --pc=0x2000 \
  -l --log=spike.log --log-commits programa.elf
riscv-tools trace-compare --spike-log spike.log --hw-trace hw.trace --hw-format rvfi
```

O Spike executa antes um trecho próprio de inicialização a partir de `0x1000`, e o comparador não o descarta; antes de comparar, remova do log as linhas anteriores à primeira do endereço de entrada.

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
| `time`, `timeh` e `mtime` | O Spike avança o `mtime` pelo tempo do simulador, e o núcleo lê o `mtime` da plataforma ou o seu contador, então o valor lido diverge | Passar `--mask-csr time,timeh`, que ignora o valor lido e o que for calculado a partir dele (o `mtime` mapeado em memória pede `--mask-mmio BASE:TAMANHO`) |
| `mcycle`, `cycle`, `mhpmcounter`, `hpmcounter` | Contam ciclos e eventos do hardware, que o Spike não modela | Passar em `--mask-csr` os contadores que o programa lê, por nome (`mcycle`, `cycle`) ou por número |
| Interrupções assíncronas (`MTIP`, `MSIP`, `MEIP`) | A interrupção chega num ciclo do hardware e o Spike não a recebe no mesmo ponto do programa | Só comparar programas sem interrupção assíncrona, ou injetar a interrupção no Spike no mesmo `pc` |
| Exceções | O Spike não escreve linha de commit para a instrução que gera a exceção e mostra o tratador em seguida | Descarta o registro com `trap = 1`, conta o descarte e confere o `pc` do registro seguinte |
| `--mask-interrupts` | O comparador pula o tratador de todo registro com `intr`, que aqui marca também o tratador de exceção | Usar a opção só em programas sem exceção |
| Falhas de acesso (`PRIV_ACCESS_FAULTS`) | O mapa de memória do núcleo difere do do Spike, que tem o seu próprio | Rodar o Spike com o mesmo mapa ou evitar o acesso fora dele |

## 6. Caminho dos Dados até o Registro

Com `rvfi_trace` em `true`, o núcleo instancia duas entidades. A `trace_pipe` (`src/trace/trace_pipe.vhd`) leva os dados de cada instrução em paralelo ao pipeline, de ID até WB, com um estágio por registrador de barreira (ID/EX, EX/MEM e MEM/WB) e a habilitação de cada um deles. A `trace_retire` (`src/trace/trace_retire.vhd`) é combinacional e monta o registro em WB, com esses dados e com a escrita que o estágio WB faz no banco de registradores. Com `ISA_ZILSD`, a `trace_pair` (`src/trace/trace_pair.vhd`) guarda o acesso da primeira micro-operação de um par e o junta ao registro da segunda. No modo de depuração a `trace_pipe` marca cada ciclo, e o que roda nele não sai no registro. Com `rvfi_trace` em `false` nenhuma delas é usada pelo registro.

| Dado | Origem | Estágio em que entra |
| :--- | :--- | :--- |
| `insn` | Saída do registrador IF/ID | ID/EX |
| `pc_rdata` | `pc` da instrução, saída do registrador IF/ID | ID/EX |
| `rs1_addr`, `rs2_addr` | Índices que o estágio ID extrai da instrução | ID/EX |
| `rs1_rdata`, `rs2_rdata` | Valores depois do adiantamento, os operandos que a instrução usa em EX | EX/MEM |
| `pc_wdata` | Vetor do trap, `mepc` num `MRET`, alvo do desvio ou do salto tomado, ou `pc + 4` | EX/MEM |
| `mem_addr` | Efetivo, a soma do somador da ULA, em bytes e sem alinhar | EX/MEM |
| `mem_wdata`, `mem_wmask` | Dado alinhado e máscara de bytes do store | EX/MEM |
| `intr` | Marca que um trap arma e a próxima instrução a sair de EX leva | EX/MEM |

A validade não passa pela `trace_pipe`, e é a do pipeline (`memwb_valid`, no primeiro ciclo da instrução em WB). A exceção é a parte que o pipeline descarta, então a `trace_pipe` a marca com um pulso próprio de um ciclo. A exceção de EX viaja com os dados até WB. A de MEM limpa o registrador MEM/WB mesmo com o pipeline parado, então os dados dela vão para WB no mesmo ciclo.

A `trace_retire` decide pela instrução quais campos ficam em zero: os fontes que ela não lê, o destino quando nada é escrito e os campos de memória fora de loads e stores.

## 7. Verificação

| Onde | O que confere |
| :--- | :--- |
| Testes por entidade (`make test`) | O caminho até WB, a montagem do registro, os campos de cada classe de instrução, a sequência inteira sob interrupções e o formato do arquivo |
| Provas formais (`make formal`) | As regras dos campos na `trace_retire`, por indução, e o caminho, as marcas `trap` e `intr` na `trace_pipe`, limitadas a 8 ciclos ([FORMAL.md](../formal/FORMAL.md)) |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
