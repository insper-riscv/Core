# Extensão Zcmp: Implementação no Core

Este documento descreve como o Core executa as instruções da `Zcmp`, que depende da [Zca](../Zca/description.md). O que o manual exige está em [instructions.md](instructions.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 28, "Zc*", seções 28.9 (Zcmp) e 28.13 (push e pop), versão 1.0.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante do `config_pkg` | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZCMP` | `false` | Instancia o sequenciador; exige `ISA_ZCA` |

## 3. Estrutura

| Etapa | Entidade | Função |
| :--- | :--- | :--- |
| ID | `zcmp_sequencer` | Troca a instrução por uma sequência de instruções de 32 bits |

## 4. Sequência no Estágio ID

Cada instrução vira stores ou loads, `addi sp`, `addi a0` e `jalr`, uma por ciclo em que o ID/EX aceita uma instrução. O IF/ID e o PC ficam parados até a última micro-operação, e um flush do IF/ID recomeça a sequência.

| Item | Comportamento |
| :--- | :--- |
| `sp` | Só muda depois das memórias; o salto de `cm.popret` e `cm.popretz` é a última micro-operação |
| Exceção no meio | `mepc` é o endereço da instrução; ao voltar, ela roda inteira |
| Interrupção e NMI | Não são tomadas entre as micro-operações |
| `minstret` e trace | Uma retirada por instrução, na última micro-operação |

## 5. Parada do Pipeline

A instrução ocupa o estágio ID por uma micro-operação a cada ciclo, mais as esperas de memória e de dependência de load de cada uma.

## 6. Verificação

| Nível | Cobertura |
| :--- | :--- |
| Entidade `zcmp_sequencer` | A sequência de cada instrução, listas, ajustes, paradas e flush |
| Núcleo | Programas com push, pop, retornos e traps no meio da sequência |
| Núcleo contra o Spike | `tests/priv/zcmp.S`: todas as listas e todos os pares de registradores, formas reservadas, `minstret` e falhas de acesso no meio da sequência |
| Prova formal | `formal/zcmp_sequencer_props.sv`: cada instrução vira as micro-operações do manual, na ordem e no número exatos |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
