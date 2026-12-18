# Modo Usuário: Requisitos

Manual privilegiado ([Machine-Level ISA](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html)).

Este documento reúne o que o manual do RISC-V exige de um núcleo com os modos máquina e usuário, sem supervisor. A fonte é o manual privilegiado v20260120. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

O modo usuário é o nível de menor privilégio (código `00`). A presença dele é anunciada pelo bit `U` do `misa`. Uma exceção ou interrupção leva ao modo máquina, e `MRET` volta ao modo guardado em `mstatus.MPP`.

## 2. Instruções Privilegiadas

| Instrução | [31:20] | `rs1` | `funct3` | `rd` | `opcode` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `ECALL` | `0x000` | `x0` | `000` | `x0` | `1110011` |
| `MRET` | `0x302` | `x0` | `000` | `x0` | `1110011` |
| `WFI` | `0x105` | `x0` | `000` | `x0` | `1110011` |

No modo usuário, `MRET` é ilegal, `WFI` é ilegal quando `mstatus.TW` vale 1 e `ECALL` gera a causa 8.

## 3. Estado

| Campo ou CSR | Exigência |
| :--- | :--- |
| `mstatus.MPP` | Guarda o modo anterior; só aceita modos que existem |
| `mstatus.MPRV` | Loads e stores do modo máquina usam o privilégio de `MPP`; um `MRET` para o modo usuário o zera |
| `mstatus.TW` | Torna `WFI` ilegal fora do modo máquina |
| `mcounteren` | Libera cada contador para o modo usuário |
| `menvcfg`, `menvcfgh` | Existem quando há modo usuário |

## 4. Referências

| Volume | Seção | Título |
| :--- | :--- | :--- |
| II | 3.1.6 | Registradores de estado da máquina |
| II | 3.1.11 | `mcounteren` |
| II | 3.1.18 | `menvcfg` |
| II | 3.3 | Instruções privilegiadas do modo máquina |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
