# Zba: Instruções

Este documento reúne o que o manual do RISC-V exige da extensão `Zba` no RV32. A fonte é o capítulo de manipulação de bits do [manual não privilegiado v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). A implementação no Core está em [description.md](description.md).

## 1. Semântica

| Instrução | `rd` |
| :--- | :--- |
| `sh1add rd, rs1, rs2` | $rd = (rs1 \ll 1) + rs2$ |
| `sh2add rd, rs1, rs2` | $rd = (rs1 \ll 2) + rs2$ |
| `sh3add rd, rs1, rs2` | $rd = (rs1 \ll 3) + rs2$ |

Nenhuma delas gera exceção, e a escrita em `x0` é descartada. A latência de cada instrução é a mesma para qualquer valor dos operandos.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
