# Extensão B: Implementação no Core

A `B` é o nome do conjunto [Zba](../Zba/description.md), [Zbb](../Zbb/description.md) e [Zbs](../Zbs/description.md). Ela não acrescenta instrução nem hardware. O que o manual exige está em [instructions.md](instructions.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 29, Bit Manipulation Extensions, seção 29.1 (B), versão 1.0.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante do `config_pkg` | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_B` | `false` | Declara a `B`; a elaboração exige `ISA_ZBA`, `ISA_ZBB` e `ISA_ZBS` |
| `ISA_ZBA`, `ISA_ZBB`, `ISA_ZBS` | `false` | Instanciam os decodificadores e as unidades |

Numa plataforma, o `riscv-tools` liga as três quando o perfil pede a `B`.

## 3. O que o software enxerga

Com as três extensões ligadas, a constante derivada `CAP_B` vale `true`, o bit B (bit 1) do `misa` lê 1, e o nome do perfil e o `-march` trazem a letra `B` no lugar de `_zba_zbb_zbs`.

## 4. Verificação

A verificação é a das três extensões. A matriz de perfis constrói a `B` como grupo, e os testes do `misa` conferem o bit.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
