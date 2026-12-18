# Extensão Zba: Instruções

Capítulo 29 do manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

Este documento reúne o que o manual do RISC-V exige da extensão `Zba` no RV32 (soma com um operando deslocado, usada no cálculo de endereços de vetores). A fonte é o manual de ISA não privilegiada v20260120. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

Os operandos vêm de registradores, ou de `rs1` e um imediato nas formas com imediato, e o resultado de 32 bits vai para `rd`. Nenhuma instrução gera exceção, e a escrita em `x0` é descartada. A latência não depende do valor dos operandos.

## 2. Codificação

| Instrução | `opcode` | [31:25] | [24:20] | `funct3` |
| :--- | :--- | :--- | :--- | :--- |
| `sh1add` | `0110011` | `0010000` | `rs2` | `010` |
| `sh2add` | `0110011` | `0010000` | `rs2` | `100` |
| `sh3add` | `0110011` | `0010000` | `rs2` | `110` |

## 3. Semântica

| Instrução | `rd` |
| :--- | :--- |
| `sh1add` | $(rs1 \ll 1) + rs2$ |
| `sh2add` | $(rs1 \ll 2) + rs2$ |
| `sh3add` | $(rs1 \ll 3) + rs2$ |

## 4. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 29 | 29.2 | Zba: Address generation, Version 1.0.0 |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
