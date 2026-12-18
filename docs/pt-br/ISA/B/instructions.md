# Extensão B: Instruções

Capítulo 29 do manual ([Bit Manipulation Extensions](https://docs.riscv.org/reference/isa/v20260120/unpriv/b-st-ext.html)), seção 29.1.

A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

A `B` contém as três extensões abaixo e nenhuma instrução própria. A `Zbc` e as `Zbk*` não fazem parte dela.

| Extensão | Instruções | Requisitos |
| :--- | :--- | :--- |
| `Zba` | `sh1add`, `sh2add`, `sh3add` | [Zba](../Zba/instructions.md) |
| `Zbb` | `andn`, `orn`, `xnor`, `rol`, `ror`, `rori`, `rev8`, `clz`, `ctz`, `cpop`, `sext.b`, `sext.h`, `zext.h`, `orc.b`, `min`, `minu`, `max`, `maxu` | [Zbb](../Zbb/instructions.md) |
| `Zbs` | `bclr`, `bclri`, `bext`, `bexti`, `binv`, `binvi`, `bset`, `bseti` | [Zbs](../Zbs/instructions.md) |

## 2. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 29 | 29.1 | "B" Extension for Bit Manipulation, Version 1.0.0 |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
