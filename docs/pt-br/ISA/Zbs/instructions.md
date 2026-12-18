# Zbs: Instruções

Este documento reúne o que o manual do RISC-V exige da extensão `Zbs` no RV32. A fonte é o capítulo de manipulação de bits do [manual não privilegiado v20260120](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html). A implementação no Core está em [description.md](description.md).

## 1. Semântica

| Instrução | `rd` |
| :--- | :--- |
| `bclr rd, rs1, rs2` | $rs1$ com o bit da posição apagado |
| `bclri rd, rs1, shamt` | $rs1$ com o bit da posição apagado |
| `bext rd, rs1, rs2` | o bit da posição de $rs1$, 0 ou 1 |
| `bexti rd, rs1, shamt` | o bit da posição de $rs1$, 0 ou 1 |
| `binv rd, rs1, rs2` | $rs1$ com o bit da posição invertido |
| `binvi rd, rs1, shamt` | $rs1$ com o bit da posição invertido |
| `bset rd, rs1, rs2` | $rs1$ com o bit da posição ligado |
| `bseti rd, rs1, shamt` | $rs1$ com o bit da posição ligado |

Nenhuma delas gera exceção, e a escrita em `x0` é descartada. A latência de cada instrução é a mesma para qualquer valor dos operandos.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
