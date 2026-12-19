# Extensão Zilsd: Instruções

Capítulo 35 do manual (["Zilsd", "Zclsd" Extensions for Load/Store pair for RV32](https://docs.riscv.org/reference/isa/v20260120/unpriv/zilsd.html)), seção 35.1.

Este documento reúne o que o manual do RISC-V exige da extensão `Zilsd`, que só existe no RV32. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

`ld` e `sd` movem 64 bits entre a memória e um par de registradores, usando as codificações que o RV64 dá a elas.

## 2. Codificação

| Instrução | Opcode | `funct3` | Operação |
| :--- | :--- | :--- | :--- |
| `ld rd, imm(rs1)` | `LOAD` | `011` | Carrega `rd` com os bits 31 a 0 e `rd+1` com os bits 63 a 32 |
| `sd rs2, imm(rs1)` | `STORE` | `011` | Grava `rs2` e `rs2+1` na mesma ordem |

## 3. Regras

| Regra | Exigência |
| :--- | :--- |
| Registrador do par | Número par; os ímpares são reservados |
| `ld` com `rd` = `x0` | As duas palavras são descartadas e `x1` não é escrito |
| `sd` com `rs2` = `x0` | As duas palavras são zero e `x1` não é lido |
| Decomposição | O acesso pode virar dois acessos de 4 bytes, em qualquer ordem e interrompíveis |
| Exceção em um `ld` | O registrador base mantém o valor original; o outro registrador do par pode ter mudado |
| Alinhamento | Só é natural com endereço múltiplo de 8; os demais seguem as regras de acesso desalinhado |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
