# Zcmt: Fragmento de Boot

O fragmento `src/Zcmt/boot.inc` zera o CSR `jvt`. O contrato de inclusão, a ordem e os registradores usados estão em [04-contrato-de-boot.md](../../contracts/04-contrato-de-boot.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Macro | `RV_ISA_ZCMT` |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), capítulo 28, seção 28.14.3 |
| Registrador temporário | Nenhum |

## 2. Estado deixado

| CSR | Valor | Motivo |
| :--- | :--- | :--- |
| `jvt` | 0 | Nenhum programa herda a tabela de uma execução anterior |

A tabela é de cada programa. Quem a usa escreve `jvt` no início, como descrito na seção 7 de [description.md](description.md).

## 3. Tamanho

É 1 instrução (4 bytes), sem registrador temporário.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
