# Extensão Zbkb: Instruções

Capítulo 29 do manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

Este documento reúne o que o manual do RISC-V exige da extensão `Zbkb` no RV32 (lógica com negação, rotação, empacotamento e permutações de bits e bytes). A fonte é o manual de ISA não privilegiada v20260120. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

Os operandos vêm de registradores, ou de `rs1` e um imediato nas formas com imediato, e o resultado de 32 bits vai para `rd`. Nenhuma instrução gera exceção, e a escrita em `x0` é descartada. A latência não depende do valor dos operandos.

## 2. Codificação

| Instrução | `opcode` | [31:25] | [24:20] | `funct3` |
| :--- | :--- | :--- | :--- | :--- |
| `andn` | `0110011` | `0100000` | `rs2` | `111` |
| `orn` | `0110011` | `0100000` | `rs2` | `110` |
| `xnor` | `0110011` | `0100000` | `rs2` | `100` |
| `rol` | `0110011` | `0110000` | `rs2` | `001` |
| `ror` | `0110011` | `0110000` | `rs2` | `101` |
| `rori` | `0010011` | `0110000` | `shamt` | `101` |
| `rev8` | `0010011` | `0110100` | `11000` | `101` |
| `brev8` | `0010011` | `0110100` | `00111` | `101` |
| `pack` | `0110011` | `0000100` | `rs2` | `100` |
| `packh` | `0110011` | `0000100` | `rs2` | `111` |
| `zip` | `0010011` | `0000100` | `01111` | `001` |
| `unzip` | `0010011` | `0000100` | `01111` | `101` |

## 3. Semântica

| Instrução | `rd` |
| :--- | :--- |
| `andn` | $rs1 \land \lnot rs2$ |
| `orn` | $rs1 \lor \lnot rs2$ |
| `xnor` | $\lnot(rs1 \oplus rs2)$ |
| `rol` | $rs1$ rodado à esquerda de $rs2[4:0]$ |
| `ror` | $rs1$ rodado à direita de $rs2[4:0]$ |
| `rori` | $rs1$ rodado à direita de `shamt` |
| `rev8` | os bytes de $rs1$ em ordem invertida |
| `brev8` | os bits de cada byte de $rs1$ em ordem invertida |
| `pack` | $rs2[15:0]$ na metade alta e $rs1[15:0]$ na baixa |
| `packh` | $rs2[7:0]$ no byte 1 e $rs1[7:0]$ no byte 0 |
| `zip` | intercala os bits das metades baixa e alta de $rs1$ |
| `unzip` | junta os bits pares na metade baixa e os ímpares na alta |

## 4. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 29 | 29.6 | Zbkb: Bit-manipulation for Cryptography, Version 1.0.0 |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
