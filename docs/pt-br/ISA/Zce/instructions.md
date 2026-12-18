# Extensão Zce: Instruções

Capítulo 28 do manual (["Zc*" Extension for Code Size Reduction](https://docs.riscv.org/reference/isa/v20260120/unpriv/zc.html)).

Este documento reúne o que o manual do RISC-V exige do grupo `Zce`. A fonte é o manual de ISA não privilegiada v20260120, seção 28.3. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

A `Zce` é o grupo de redução de código para microcontroladores. Ela não define instrução própria: é o nome das extensões que reúne.

## 2. Composição

| Base | Extensões da `Zce` |
| :--- | :--- |
| RV32 sem `F` | `Zca`, `Zcb`, `Zcmp`, `Zcmt` |
| RV32 com `F` | `Zca`, `Zcb`, `Zcmp`, `Zcmt`, `Zcf` |
| RV64 | `Zca`, `Zcb`, `Zcmp`, `Zcmt` |

| Membro | Conteúdo | Documento |
| :--- | :--- | :--- |
| `Zca` | Formas inteiras de 16 bits da extensão `C` | [Zca](../Zca/instructions.md) |
| `Zcb` | Mais loads, stores e operações curtas | [Zcb](../Zcb/instructions.md) |
| `Zcmp` | `cm.push`, `cm.pop`, `cm.popret`, `cm.popretz`, `cm.mva01s` e `cm.mvsa01` | [Zcmp](../Zcmp/instructions.md) |
| `Zcmt` | `cm.jt`, `cm.jalt` e o CSR `jvt` | [Zcmt](../Zcmt/instructions.md) |

A `Zcmop` não faz parte da `Zce`.

## 3. Dependências

Os membros arrastam a `Zicsr` (pela `Zcmt`). As instruções de multiplicação e de extensão de bits que a `Zcb` comprime só existem com a extensão correspondente (`Zmmul` para `c.mul`, `Zbb` para `c.sext.b`, `c.zext.h` e `c.sext.h`, e `Zba` para `c.zext.w`, que é de RV64).

## 4. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 28 | 28.3 | Zce |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
