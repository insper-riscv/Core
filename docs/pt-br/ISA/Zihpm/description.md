# Zihpm no Core

Este documento descreve como o Core implementa os contadores de eventos do Zihpm. O que o manual exige está em [instructions.md](instructions.md), a conformidade de cada exigência está em [conformance.md](conformance.md), o bloco contador e o `time` estão em [Zicntr](../Zicntr/description.md), e o banco de CSRs que hospeda os contadores (leitura, escrita atômica, ilegalidade) está em [Zicsr](../Zicsr/description.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 6, Zicntr and Zihpm Extensions for Counters, versão 2.0 (seção 6.1.2, Zihpm) |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Parâmetro | Onde é definido | Padrão | Efeito |
| :--- | :--- | :--- | :--- |
| `ISA_ZIHPM` | constante do `config_pkg` | `false` | Liga a extensão: contadores de eventos reais e os espelhos somente leitura; exige `ISA_ZICSR` |
| `hpm_counters` | generic do `core` | 29 | Quantidade de contadores reais, de 0 a 29, nos índices de 3 a $2+$`hpm_counters` |
| `hpm_width` | generic do `core` | 64 | Largura em bits de cada contador real, de 0 a 64 |

A elaboração falha se `ISA_ZIHPM` for ligado sem `ISA_ZICSR`. O Zihpm independe do Zicntr e funciona sem ele. Sem `ISA_ZIHPM` os endereços de `mhpmcounterK`, `mhpmcounterKh` e `mhpmeventK`, que a especificação privilegiada exige, continuam existindo, leem zero e ignoram a escrita, e `hpmcounterK` e `hpmcounterKh` são ilegais. Os dois parâmetros de quantidade e de largura pertencem ao manifesto do perfil, e o valor de `hpm_counters` e de `hpm_width` de cada perfil sai de lá.

Com `hpm_width` igual a 0 nenhum índice tem contador real, como se `hpm_counters` fosse 0.

## 3. Organização

Com `ISA_ZIHPM`, o Core define os 29 índices de 3 a 31 em cinco faixas de 32 endereços. O índice $K$ é o endereço de base da faixa mais $K$.

| CSR | Faixa | Escrita |
| :--- | :--- | :--- |
| `mhpmeventK` | $0x320 + K$ | Sim, guarda um código de 4 bits (os bits superiores leem zero) |
| `mhpmcounterK` | $0xB00 + K$ | Sim |
| `mhpmcounterKh` | $0xB80 + K$ | Sim |
| `hpmcounterK` | $0xC00 + K$ | Não |
| `hpmcounterKh` | $0xC80 + K$ | Não |

O banco decodifica a faixa pelos 7 bits altos do endereço e o índice pelos 5 bits baixos, de modo que a decodificação não compara o endereço inteiro. Escrever em `hpmcounterK` ou `hpmcounterKh` é acesso ilegal em qualquer índice, por serem CSRs somente leitura. Os endereços que o manual privilegiado não define dentro das faixas (`0x321`, `0x322`, `0xB01` e `0xB81`) são ilegais.

### 3.1. Índices reais e índices fixos em zero

| Índice $K$ | Leitura de qualquer CSR do índice | Escrita |
| :--- | :--- | :--- |
| $3 \le K < 3 + $`hpm_counters` | Valor do registrador | Efetiva, exceto nos espelhos |
| $K \ge 3 + $`hpm_counters` | Zero | Ignorada, sem exceção |

O manual permite fixar qualquer contador em zero, mas o endereço existe, e por isso o acesso a um índice sem contador não gera exceção. Um programa descobre quantos contadores o perfil tem escrevendo um padrão em `mhpmcounterK` e lendo de volta.

### 3.2. Largura do contador

Um contador de $W$ bits (`hpm_width`) guarda os $\min(W,32)$ bits baixos na metade baixa e os $W-32$ bits restantes na metade alta, quando $W>32$. Os bits de cada metade acima da largura leem zero, e uma escrita guarda só os bits que cabem. O contador volta a zero depois de $2^W-1$.

## 4. Estrutura

O banco `hpm_counter_bank` tem, para cada contador real, um seletor de evento, um bit de inibição e um contador próprio. Os contadores não compartilham somador, e cada um é uma instância do bloco descrito em [Zicntr](../Zicntr/description.md), com a largura da metade alta definida por `hpm_width`. A leitura escolhe o registrador pelo índice com uma árvore de multiplexadores de 32 entradas por faixa, e o índice sem contador devolve zero.

## 5. Regra de contagem

Um contador soma 1 em cada ciclo em que o bit do vetor de eventos escolhido pelo código vale `'1'`, o código não é zero e o bit de inibição do contador vale `'0'`. Um código fora da tabela de eventos não conta, mesmo que o bit do vetor valha `'1'`. Uma escrita explícita em uma metade vence o incremento do mesmo ciclo. No Core o vetor de eventos passa por um registrador, então o contador soma no ciclo seguinte ao do evento, e a leitura do banco é registrada, dentro do ciclo de espera de toda instrução CSR (veja a seção 4.1 de [Zicsr](../Zicsr/description.md)).

## 6. Tabela de eventos

O vetor de eventos tem 16 bits, um por código, e o bit 0 é sempre zero.

| Código | Evento | Condição de contagem | Origem |
| :---: | :--- | :--- | :--- |
| 0 | Nenhum | Nunca conta | Não se aplica |
| 1 | Parada da multiplicação ou divisão | Ciclo em que a unidade M segura o pipeline | Core |
| 2 | Espera por memória externa | Ciclo em que um acesso de dados pela porta externa aguarda o sinal de pronto | Core |
| 3 | Desvio ou salto tomado | Desvio condicional com condição verdadeira, `JAL` ou `JALR`, com o pipeline andando | Core |
| 4 | Acesso desalinhado | Primeiro ciclo de um acesso desalinhado executado em duas etapas | Core |
| 5 | Falha da cache de instruções | Pulso da cache de instruções, no bit 0 da entrada externa de eventos | Fora do Core |
| 6 | Falha da cache de dados | Pulso da cache de dados, no bit 1 da entrada externa de eventos | Fora do Core |
| 7 | Espera pela memória de instruções | Ciclo de espera pela memória de instruções, no bit 2 da entrada externa de eventos | Fora do Core |
| 8 | Parada por dependência de load | Ciclo em que a detecção de load-use segura o fetch sem outra parada ativa | Core |
| 9 | Operação fundida | Ciclo em que a unidade M conclui uma operação reaproveitando o resultado da anterior | Core |
| 10 a 15 | Reservados | Nunca contam | Não se aplica |

O evento 9 conta a fusão de pares de multiplicação ou divisão (por exemplo `MULH` seguido de `MUL` com os mesmos operandos), descrita em [M](../M/description.md). Os eventos 5 a 7 só contam se o SoC ligar a entrada externa de eventos do Core, que por padrão vale zero.

## 7. `mcountinhibit`

O registrador `mcountinhibit` fica em `0x320`, e os bits de `mcycle` e `minstret` estão em [Zicntr](../Zicntr/description.md). O registrador existe em todo perfil com `ISA_ZICSR`, e sem `ISA_ZIHPM` os bits de 3 a 31 leem zero.

| Bit | Inibe | Existe quando |
| :--- | :--- | :--- |
| $3+k$ | O contador de eventos de índice $3+k$ | $k <$ `hpm_counters` |
| Demais de 3 a 31 | Nada | Nunca, leem zero e ignoram escrita |

Um contador inibido mantém o valor e continua legível e gravável.

## 8. Verificação

| Camada | O que garante |
| :--- | :--- |
| Teste de entidade do banco | Cada índice real conta o evento escolhido, o índice sem contador lê zero e ignora a escrita, a inibição age por bit, a escrita explícita vence o incremento, a metade alta avança no vai-um, a largura trunca os bits altos e o código fora da tabela conta zero, com 0, 1, 3, 4 e 29 contadores e larguras de 0, 1, 32, 33, 40 e 64 bits |
| Prova formal de `csr_file` com Zihpm | `formal/csr_hpm_props.sv`: os 29 índices das cinco faixas, a ilegalidade dos espelhos e dos endereços não definidos, a leitura zero além de `hpm_counters`, o modelo de cada contador e a decodificação sem sobreposição, com 29, 4, 2, 5 e 3 contadores e larguras de 33, 64, 40, 20 e 0 bits, mais um mutante por propriedade |
| Prova formal de `counter64` (no Common-Components) | Valor ideal da largura escolhida, de 1 a 64 bits, com escrita truncada |

O procedimento das provas está em [FORMAL.md](../../formal/FORMAL.md).

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
