# Extensão Zbkx: Instruções

Capítulo 29 do manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

Este documento reúne o que o manual do RISC-V exige da extensão `Zbkx` no RV32 (consultas a uma tabela de nibbles ou bytes guardada em um registrador). A fonte é o manual de ISA não privilegiada v20260120. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

Os operandos vêm de registradores, ou de `rs1` e um imediato nas formas com imediato, e o resultado de 32 bits vai para `rd`. Nenhuma instrução gera exceção, e a escrita em `x0` é descartada. A latência não depende do valor dos operandos.

## 2. Codificação

| Instrução | `opcode` | [31:25] | [24:20] | `funct3` |
| :--- | :--- | :--- | :--- | :--- |
| `xperm4` | `0110011` | `0010100` | `rs2` | `010` |
| `xperm8` | `0110011` | `0010100` | `rs2` | `100` |

## 3. Semântica

| Instrução | `rd` |
| :--- | :--- |
| `xperm4` | cada nibble é o nibble de $rs1$ indexado pelo de $rs2$ (0 se o índice passa de 7) |
| `xperm8` | cada byte é o byte de $rs1$ indexado pelo de $rs2$ (0 se o índice passa de 3) |

## 4. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 29 | 29.8 | Zbkx: Crossbar permutations, Version 1.0.0 |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
