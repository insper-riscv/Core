# Smrnmi: Requisitos

Manual privilegiado, capítulo 8 (["Smrnmi" Extension](https://docs.riscv.org/reference/isa/v20260120/priv/smrnmi.html)).

Este documento reúne o que o manual do RISC-V exige da interrupção não mascarável retomável. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

Uma NMI comum sobrescreve `mepc` e `mcause` e não permite voltar. A `Smrnmi` dá à NMI os seus próprios CSRs e a instrução `MNRET`, e o bit `NMIE` impede que outra NMI apague o estado antes de ele ser salvo.

## 2. Instrução

| Instrução | [31:20] | `rs1` | `funct3` | `rd` | `opcode` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `MNRET` | `0x702` | `x0` | `000` | `x0` | `1110011` |

`MNRET` só existe no modo máquina: volta a `mnepc`, no modo de `mnstatus.MNPP`, e liga `NMIE`.

## 3. CSRs

| CSR | Endereço | Conteúdo |
| :--- | :--- | :--- |
| `mnscratch` | `0x740` | Uso livre do tratador |
| `mnepc` | `0x741` | PC da instrução interrompida |
| `mncause` | `0x742` | Causa da NMI, com o bit de interrupção |
| `mnstatus` | `0x744` | `NMIE` (bit 3) e `MNPP` (bits 12 e 11) |

## 4. Operação

`NMIE` sai do reset em zero e, enquanto vale zero, as interrupções ficam mascaradas. O software só consegue ligá-lo. Os endereços dos tratadores são definidos pela plataforma.

## 5. Referências

| Volume | Seção | Título |
| :--- | :--- | :--- |
| II | 8.1 | RNMI Interrupt Signals |
| II | 8.2 | RNMI Handler Addresses |
| II | 8.3 | RNMI CSRs |
| II | 8.4 | MNRET Instruction |
| II | 8.5 | RNMI Operation |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
