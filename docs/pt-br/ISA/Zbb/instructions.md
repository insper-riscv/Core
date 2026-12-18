# Zbb: Instruções

Este documento reúne o que o manual do RISC-V exige da extensão `Zbb` no RV32. A fonte é o capítulo de manipulação de bits do [manual não privilegiado v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). A implementação no Core está em [description.md](description.md).

## 1. Semântica

| Instrução | `rd` |
| :--- | :--- |
| `andn rd, rs1, rs2` | $rs1 \land \lnot rs2$ |
| `orn rd, rs1, rs2` | $rs1 \lor \lnot rs2$ |
| `xnor rd, rs1, rs2` | $\lnot(rs1 \oplus rs2)$ |
| `rol rd, rs1, rs2` | $rs1$ rodado à esquerda de $rs2[4:0]$ |
| `ror rd, rs1, rs2` | $rs1$ rodado à direita de $rs2[4:0]$ ou de `shamt` |
| `rori rd, rs1, shamt` | $rs1$ rodado à direita de $rs2[4:0]$ ou de `shamt` |
| `rev8 rd, rs1` | os bytes de $rs1$ em ordem invertida |
| `clz rd, rs1` | zeros à esquerda de $rs1$ (32 se $rs1 = 0$) |
| `ctz rd, rs1` | zeros à direita de $rs1$ (32 se $rs1 = 0$) |
| `cpop rd, rs1` | quantidade de bits em 1 de $rs1$ |
| `sext.b rd, rs1` | $rs1[7:0]$ com o sinal estendido |
| `sext.h rd, rs1` | $rs1[15:0]$ com o sinal estendido |
| `zext.h rd, rs1` | $rs1[15:0]$ estendido com zero |
| `orc.b rd, rs1` | cada byte vira `0xFF` se tiver um bit em 1 e `0x00` caso contrário |
| `min rd, rs1, rs2` | o menor de $rs1$ e $rs2$, com sinal |
| `minu rd, rs1, rs2` | o menor de $rs1$ e $rs2$, sem sinal |
| `max rd, rs1, rs2` | o maior de $rs1$ e $rs2$, com sinal |
| `maxu rd, rs1, rs2` | o maior de $rs1$ e $rs2$, sem sinal |

Nenhuma delas gera exceção, e a escrita em `x0` é descartada. A latência de cada instrução é a mesma para qualquer valor dos operandos.

Com `ISA_ZBKB = true`, a palavra de `zext.h` é o `pack` com `rs2 = x0` e é a Zbkb que a reivindica, com o mesmo resultado.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
