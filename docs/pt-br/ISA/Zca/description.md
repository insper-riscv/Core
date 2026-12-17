# Zca, Zcb e Zcmop: Implementação no Core

Este documento descreve como o Core busca e executa as instruções de 16 bits. O que o manual exige está em [instructions.md](instructions.md).

## 1. Configuração

| Constante | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZCA` | `false` | Alinhador na busca, descompressor no estágio ID, PC de 2 em 2 e bit `C` do `misa` |
| `ISA_ZCB` | `false` | Formas do `Zcb` no descompressor |
| `ISA_ZCMOP` | `false` | `c.mop.n` no descompressor |
| `ISA_ZCMP` | `false` | Sequenciador de `cm.push`, `cm.pop`, `cm.popret`, `cm.popretz`, `cm.mva01s` e `cm.mvsa01` |

Com `ISA_ZCA = false`, o alinhador e o descompressor não existem na elaboração e o núcleo é o mesmo de antes.

## 2. Busca

As memórias de instrução continuam entregando palavras alinhadas de 32 bits. O alinhador monta a instrução a partir da palavra lida e de um registrador de meia palavra.

| `pc[1]` | Meia palavra guardada | Instrução | Palavra lida |
| :--- | :--- | :--- | :--- |
| 0 | não usada | começa na palavra lida | a do `pc` |
| 1 | válida, 16 bits | a guardada | nenhuma é necessária |
| 1 | válida, 32 bits | guardada mais a metade baixa da palavra lida | a seguinte |
| 1 | inválida | incompleta: bolha, e a metade alta é guardada | a do `pc` |

Código sequencial não perde ciclos. Só um desvio para um endereço múltiplo de 2 e não de 4 gasta um ciclo a mais, curta ou longa a instrução, para que a decisão de parar o PC não dependa da palavra lida. Todo redirecionamento do PC descarta a meia palavra, inclusive o do `FENCE.I` e a repetição de uma falha da cache de instruções.

Uma instrução partida pode cruzar duas linhas da cache de instruções. Cada metade é uma busca comum, e a repetição volta ao endereço da instrução.

## 3. Decodificação

O descompressor converte a instrução de 16 bits na de 32 antes do decodificador mestre, no estágio ID. Uma codificação reservada vira uma palavra que nenhum decodificador reivindica, e o núcleo gera instrução ilegal.

## 4. Desvios e Exceções

| Item | Comportamento |
| :--- | :--- |
| Alvo de desvio e salto | Múltiplo de 2; a causa 0 não existe |
| `mepc` | O bit 1 é gravável |
| Ligação de `jal` e `jalr` | `pc + 2` numa instrução de 16 bits |
| Falha de acesso de busca numa instrução partida | Causa 1, com `mtval` no endereço da metade que falhou |

## 4.1. Zcmp

Com `ISA_ZCMP`, o estágio ID troca cada instrução do Zcmp por uma sequência de instruções de 32 bits (stores ou loads, `addi sp`, `addi a0` e `jalr`), uma por ciclo em que o ID/EX aceita uma instrução. O IF/ID e o PC ficam parados até a última micro-operação, e um flush do IF/ID recomeça a sequência.

| Item | Comportamento |
| :--- | :--- |
| `sp` | Só muda depois das memórias; o salto de `cm.popret` e `cm.popretz` é a última micro-operação |
| Exceção no meio | `mepc` é o endereço da instrução; ao voltar, ela roda inteira |
| Interrupção | Não é tomada entre as micro-operações |
| Contador `minstret` e trace | Uma retirada por instrução, na última micro-operação |

## 5. Trace

O campo `insn` do registro RVFI traz a instrução como foi buscada, a de 16 bits estendida com zeros. A classe da instrução usada para preencher os campos de registradores e memória sai da instrução equivalente.

## 6. Verificação

| Nível | Cobertura |
| :--- | :--- |
| Entidade `zc_decompressor` | As 49152 palavras de 16 bits contra um modelo de referência escrito a partir do manual |
| Entidade `fetch_aligner` | Fluxo aleatório de instruções de 16 e 32 bits com saltos, falhas da memória e paradas |
| Núcleo | Programa com instruções partidas, ligação, alvos de 2 bytes, formas do `Zcb` e exceções, na memória direta e atrás da cache |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
