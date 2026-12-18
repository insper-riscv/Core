# Zbkb: Instruções

Este documento reúne o que o manual do RISC-V exige da extensão `Zbkb` no RV32. A fonte é o capítulo de manipulação de bits do [manual não privilegiado v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). A implementação no Core está em [description.md](description.md).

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
| `brev8 rd, rs1` | os bits de cada byte de $rs1$ em ordem invertida |
| `pack rd, rs1, rs2` | $rs2[15:0]$ na metade alta e $rs1[15:0]$ na baixa |
| `packh rd, rs1, rs2` | $rs2[7:0]$ no byte 1 e $rs1[7:0]$ no byte 0 |
| `zip rd, rs1` | intercala os bits das metades baixa e alta de $rs1$ |
| `unzip rd, rs1` | junta os bits pares na metade baixa e os ímpares na alta |

Nenhuma delas gera exceção, e a escrita em `x0` é descartada. A latência de cada instrução é a mesma para qualquer valor dos operandos.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
