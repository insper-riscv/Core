# Zbc: Instruções

Este documento reúne o que o manual do RISC-V exige da extensão `Zbc` no RV32. A fonte é o capítulo de manipulação de bits do [manual não privilegiado v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). A implementação no Core está em [description.md](description.md).

## 1. Semântica

| Instrução | `rd` |
| :--- | :--- |
| `clmul rd, rs1, rs2` | bits 31 a 0 do produto sem transporte |
| `clmulh rd, rs1, rs2` | bits 63 a 32 do produto sem transporte |
| `clmulr rd, rs1, rs2` | bits 62 a 31 do produto sem transporte |

Nenhuma delas gera exceção, e a escrita em `x0` é descartada. A latência de cada instrução é a mesma para qualquer valor dos operandos.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
