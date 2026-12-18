# Extensão Zbc: Instruções

Capítulo 29 do manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

Este documento reúne o que o manual do RISC-V exige da extensão `Zbc` no RV32 (o produto de polinômios sobre GF(2), usado em CRC e em criptografia). A fonte é o manual de ISA não privilegiada v20260120. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

Os operandos vêm de registradores, ou de `rs1` e um imediato nas formas com imediato, e o resultado de 32 bits vai para `rd`. Nenhuma instrução gera exceção, e a escrita em `x0` é descartada. A latência não depende do valor dos operandos.

## 2. Codificação

| Instrução | `opcode` | [31:25] | [24:20] | `funct3` |
| :--- | :--- | :--- | :--- | :--- |
| `clmul` | `0110011` | `0000101` | `rs2` | `001` |
| `clmulr` | `0110011` | `0000101` | `rs2` | `010` |
| `clmulh` | `0110011` | `0000101` | `rs2` | `011` |

## 3. Semântica

| Instrução | `rd` |
| :--- | :--- |
| `clmul` | bits 31 a 0 do produto sem transporte |
| `clmulr` | bits 62 a 31 do produto sem transporte |
| `clmulh` | bits 63 a 32 do produto sem transporte |

## 4. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 29 | 29.4 | Zbc: Carry-less multiplication, Version 1.0.0 |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
