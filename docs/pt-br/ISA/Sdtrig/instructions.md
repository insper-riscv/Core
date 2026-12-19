# Sdtrig: Requisitos

*RISC-V Debug Specification* 1.0, capítulo ["Sdtrig"](https://docs.riscv.org/reference/debug/_attachments/riscv-debug-specification.pdf).

Este documento reúne o que a especificação define para os gatilhos. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

A extensão não acrescenta instruções. Ela define gatilhos, configurados por CSRs, que param um hart antes de uma instrução, de um acesso à memória ou depois de um evento.

## 2. CSRs

| CSR | Endereço | Conteúdo |
| :--- | :--- | :--- |
| `tselect` | `0x7A0` | Gatilho que os demais CSRs alcançam |
| `tdata1` | `0x7A1` | Tipo, `dmode` e configuração |
| `tdata2` | `0x7A2` | Valor comparado ou causas escolhidas |
| `tdata3` | `0x7A3` | Informação extra |
| `tinfo` | `0x7A4` | Tipos que o gatilho aceita e versão |
| `tcontrol` | `0x7A5` | `mte` (bit 3) e `mpte` (bit 7) |

## 3. Tipos de `tdata1`

| Tipo | Nome |
| :--- | :--- |
| 3 | `icount` |
| 4 | `itrigger` |
| 5 | `etrigger` |
| 6 | `mcontrol6` |
| 15 | Desligado |

## 4. Ações

| Ação | Efeito |
| :--- | :--- |
| 0 | Exceção de breakpoint |
| 1 | Entrada no modo de depuração |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
