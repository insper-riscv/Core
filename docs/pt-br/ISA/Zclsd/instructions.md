# Extensão Zclsd: Instruções

Capítulo 35 do manual (["Zilsd", "Zclsd" Extensions for Load/Store pair for RV32](https://docs.riscv.org/reference/isa/v20260120/unpriv/zilsd.html)), seção 35.2.

Este documento reúne o que o manual do RISC-V exige da extensão `Zclsd`, que depende da `Zilsd` e da `Zca`. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

Formas de 16 bits do `ld` e do `sd` no RV32. As codificações são as de `c.flw` e `c.fsw`, então a `Zclsd` não convive com a `Zcf`.

## 2. Codificação

| Instrução | Quadrante e `funct3` | Deslocamento | Restrição |
| :--- | :--- | :--- | :--- |
| `c.ld rd', imm(rs1')` | `00`, `011` | De 0 a 248, múltiplo de 8 | `rd'` par de `x8` a `x14` |
| `c.sd rs2', imm(rs1')` | `00`, `111` | De 0 a 248, múltiplo de 8 | `rs2'` par de `x8` a `x14` |
| `c.ldsp rd, imm(sp)` | `10`, `011` | De 0 a 504, múltiplo de 8 | `rd` par; `x0` é reservado |
| `c.sdsp rs2, imm(sp)` | `10`, `111` | De 0 a 504, múltiplo de 8 | `rs2` par; `x0` grava zero |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
