# Extensão Zbb: Instruções

Capítulo 29 do manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)).

Este documento reúne o que o manual do RISC-V exige da extensão `Zbb` no RV32 (lógica com negação, contagem de bits, mínimo e máximo, extensão de sinal, rotação e operações por byte). A fonte é o manual de ISA não privilegiada v20260120. A implementação no Core está em [description.md](description.md).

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
| `clz` | `0010011` | `0110000` | `00000` | `001` |
| `ctz` | `0010011` | `0110000` | `00001` | `001` |
| `cpop` | `0010011` | `0110000` | `00010` | `001` |
| `sext.b` | `0010011` | `0110000` | `00100` | `001` |
| `sext.h` | `0010011` | `0110000` | `00101` | `001` |
| `zext.h` | `0110011` | `0000100` | `00000` | `100` |
| `orc.b` | `0010011` | `0010100` | `00111` | `101` |
| `min` | `0110011` | `0000101` | `rs2` | `100` |
| `minu` | `0110011` | `0000101` | `rs2` | `101` |
| `max` | `0110011` | `0000101` | `rs2` | `110` |
| `maxu` | `0110011` | `0000101` | `rs2` | `111` |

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
| `clz` | zeros à esquerda de $rs1$ (32 se $rs1 = 0$) |
| `ctz` | zeros à direita de $rs1$ (32 se $rs1 = 0$) |
| `cpop` | quantidade de bits em 1 de $rs1$ |
| `sext.b` | $rs1[7:0]$ com o sinal estendido |
| `sext.h` | $rs1[15:0]$ com o sinal estendido |
| `zext.h` | $rs1[15:0]$ estendido com zero |
| `orc.b` | cada byte vira `0xFF` se tiver um bit em 1 e `0x00` caso contrário |
| `min` | o menor, com sinal |
| `minu` | o menor, sem sinal |
| `max` | o maior, com sinal |
| `maxu` | o maior, sem sinal |

Com `ISA_ZBKB = true`, a palavra de `zext.h` é o `pack` com `rs2 = x0` e é a Zbkb que a reivindica, com o mesmo resultado.

## 4. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 29 | 29.3 | Zbb: Basic bit-manipulation, Version 1.0.0 |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
