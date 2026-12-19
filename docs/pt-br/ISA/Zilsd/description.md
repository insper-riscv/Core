# Extensão Zilsd: Implementação no Core

Este documento descreve como o Core executa o `ld` e o `sd` do RV32. O que o manual exige está em [instructions.md](instructions.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 35, "Zilsd", "Zclsd", seção 35.1, versão 1.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante do `config_pkg` | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZILSD` | `false` | Instancia o sequenciador do par e o somador do imediato; só no RV32 |

## 3. Estrutura

| Etapa | Entidade | Função |
| :--- | :--- | :--- |
| ID | `zilsd_sequencer` | Troca `ld` e `sd` por dois `lw` ou `sw` |
| ID | `adder` | Soma quatro ao imediato da palavra alta, que pode não caber nos 12 bits |

## 4. Sequência no Estágio ID

A primeira micro-operação acessa a palavra em `imm` com o registrador par e a segunda a palavra em `imm + 4` com o ímpar. O IF/ID e o PC ficam parados entre as duas.

| Item | Comportamento |
| :--- | :--- |
| Registrador base | Se `rs1` é o par de destino de um `ld`, a palavra alta vem primeiro, então só a última micro-operação escreve a base |
| Exceção no meio | `mepc` é o endereço da instrução; ao voltar, ela roda inteira |
| `mtval` | Endereço da palavra que falhou |
| Interrupção e NMI | Não são tomadas entre as micro-operações |
| PMP e falhas de acesso | Cada palavra é conferida como um acesso de 4 bytes |
| `minstret` e trace | Uma retirada por instrução; o [registro RVFI](../../pipeline/TRACE.md) junta os dois acessos num de 8 bytes, e a [RHTI](../../pipeline/RHTI.md) entrega os dois |

## 5. Parada do Pipeline

A instrução ocupa o estágio ID por duas micro-operações, mais as esperas de memória e de dependência de load de cada uma.

## 6. Verificação

| Nível | Cobertura |
| :--- | :--- |
| Entidade `zilsd_sequencer` | Todo par com toda base, ordem das micro-operações, paradas, flush e registradores ímpares |
| Núcleo contra o Spike | `tests/priv/pairs.S`: alinhamentos, base dentro do par, `x0`, imediatos no limite, `minstret`, falhas no meio do par e registradores reservados |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
