# Extensão Smepmp: Requisitos

Capítulo 6 do volume II do manual (["Smepmp" Extension for PMP Enhancements](https://docs.riscv.org/reference/isa/v20260120/priv/smepmp.html)).

Este documento reúne o que o manual do RISC-V exige da extensão `Smepmp`, que depende da [Smpmp](../Smpmp/instructions.md). A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

A `Smepmp` deixa o modo M sujeito à PMP e permite regiões que só o modo U alcança.

## 2. CSR `mseccfg`

`mseccfg` (`0x747`) e, no RV32, `mseccfgh` (`0x757`).

| Bit | Nome | Regra |
| :--- | :--- | :--- |
| 0 | `MML` | Muda o significado de `L` e de `RW = 01`; uma vez em 1, só volta a 0 no reset |
| 1 | `MMWP` | O modo M passa a ser negado onde nenhuma entrada casa; uma vez em 1, só volta a 0 no reset |
| 2 | `RLB` | Entradas travadas podem ser escritas; com `RLB` em 0 e alguma entrada com `L = 1`, não sobe mais |

## 3. Permissões com `MML`

| `L R W X` | Modo M | Modo U |
| :--- | :--- | :--- |
| 0 0 0 0 | nada | nada |
| 0 0 0 1 | nada | X |
| 0 0 1 0 | RW | R |
| 0 0 1 1 | RW | RW |
| 0 1 0 0 | nada | R |
| 0 1 0 1 | nada | RX |
| 0 1 1 0 | nada | RW |
| 0 1 1 1 | nada | RWX |
| 1 0 0 0 | nada | nada |
| 1 0 0 1 | X | nada |
| 1 0 1 0 | X | X |
| 1 0 1 1 | RX | X |
| 1 1 0 0 | R | nada |
| 1 1 0 1 | RX | nada |
| 1 1 1 0 | RW | nada |
| 1 1 1 1 | R | R |

## 4. Escritas com `MML`

Sem `RLB`, é ignorada a escrita em `pmpcfg` de uma regra travada com execução (`LRWX` igual a `1001`, `1010`, `1011` ou `1101`). O modo M não executa onde nenhuma entrada casa.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
