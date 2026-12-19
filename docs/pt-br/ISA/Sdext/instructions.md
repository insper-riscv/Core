# Sdext: Requisitos

*RISC-V Debug Specification* 1.0, capítulo ["Sdext"](https://docs.riscv.org/reference/debug/_attachments/riscv-debug-specification.pdf).

Este documento reúne o que a especificação exige do modo de depuração de um hart. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

O modo de depuração é um modo à parte, em que o hart está parado para um depurador externo. O *Debug Module* é o bloco que controla o hart: pede a parada e a retomada e entrega as instruções que o depurador quer executar.

## 2. Instrução

| Instrução | Palavra | Efeito |
| :--- | :--- | :--- |
| `DRET` | `0x7B200073` | Sai do modo de depuração; fora dele é ilegal |

## 3. CSRs

Os CSRs de depuração só existem no modo de depuração.

| CSR | Endereço | Conteúdo |
| :--- | :--- | :--- |
| `dcsr` | `0x7B0` | Versão, causa da parada, passo a passo, `EBREAK` e modo de privilégio |
| `dpc` | `0x7B1` | Endereço da próxima instrução a executar |
| `dscratch0` | `0x7B2` | Uso livre do depurador |
| `dscratch1` | `0x7B3` | Uso livre do depurador |

## 4. Causas de entrada

Da maior para a menor prioridade.

| `dcsr.cause` | Causa |
| :--- | :--- |
| 5 | Parada pedida para logo depois do reset |
| 3 | Pedido de parada |
| 1 | `EBREAK` com o bit do modo corrente em `dcsr` |
| 4 | Passo a passo |

`dpc` guarda o endereço do `EBREAK` na causa 1 e o da próxima instrução nas demais.

## 5. Operação no modo de depuração

1. Interrupções, inclusive a não mascarável, ficam mascaradas.
2. Uma exceção não desvia para o tratador nem altera `mepc`, `mcause` e `mtval`.
3. As instruções executam com privilégio de máquina, e `WFI` é um `NOP`.
4. Desvios, saltos e `AUIPC` podem ser tratados como ilegais.

## 6. Passo a passo

Com `dcsr.step`, a retomada executa uma instrução e o hart volta ao modo de depuração. Se a instrução gera um trap, a parada acontece com o PC já no tratador, antes de ele executar.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
