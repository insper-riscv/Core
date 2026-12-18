# Extensão Zbs: Instruções

Capítulo 29 do manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

Este documento reúne o que o manual do RISC-V exige da extensão `Zbs` no RV32 (apagar, extrair, inverter e ligar um bit). A fonte é o manual de ISA não privilegiada v20260120. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

Os operandos vêm de registradores, ou de `rs1` e um imediato nas formas com imediato, e o resultado de 32 bits vai para `rd`. Nenhuma instrução gera exceção, e a escrita em `x0` é descartada. A latência não depende do valor dos operandos.

## 2. Codificação

| Instrução | `opcode` | [31:25] | [24:20] | `funct3` |
| :--- | :--- | :--- | :--- | :--- |
| `bclr` | `0110011` | `0100100` | `rs2` | `001` |
| `bclri` | `0010011` | `0100100` | `shamt` | `001` |
| `bext` | `0110011` | `0100100` | `rs2` | `101` |
| `bexti` | `0010011` | `0100100` | `shamt` | `101` |
| `binv` | `0110011` | `0110100` | `rs2` | `001` |
| `binvi` | `0010011` | `0110100` | `shamt` | `001` |
| `bset` | `0110011` | `0010100` | `rs2` | `001` |
| `bseti` | `0010011` | `0010100` | `shamt` | `001` |

## 3. Semântica

| Instrução | `rd` |
| :--- | :--- |
| `bclr` | $rs1$ com o bit da posição apagado |
| `bclri` | como `bclr`, com a posição no imediato |
| `bext` | o bit da posição de $rs1$, 0 ou 1 |
| `bexti` | como `bext`, com a posição no imediato |
| `binv` | $rs1$ com o bit da posição invertido |
| `binvi` | como `binv`, com a posição no imediato |
| `bset` | $rs1$ com o bit da posição ligado |
| `bseti` | como `bset`, com a posição no imediato |

## 4. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 29 | 29.5 | Zbs: Single-bit instructions, Version 1.0.0 |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
