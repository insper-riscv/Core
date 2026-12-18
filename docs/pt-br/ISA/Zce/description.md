# Extensão Zce: Implementação no Core

Este documento descreve como o Core oferece o grupo `Zce`. O que o manual exige está em [instructions.md](instructions.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 28, "Zc*" Extension for Code Size Reduction, `Zce` versão 1.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZCE` | `false` | Nenhum hardware próprio: declara o grupo, e o nome da ISA traz `_zce` no lugar dos membros |

A `ISA_ZCE` exige `ISA_ZCA`, `ISA_ZCB`, `ISA_ZCMP` e `ISA_ZCMT` ligadas, e a elaboração falha sem uma delas. No bloco `core` de uma plataforma e nos nomes de perfil, `Zce` liga os quatro membros e a `Zicsr`.

## 3. Estrutura

Cada membro traz o seu hardware, descrito na sua pasta.

| Membro | Constante | Implementação |
| :--- | :--- | :--- |
| `Zca` | `ISA_ZCA` | [Zca](../Zca/description.md) |
| `Zcb` | `ISA_ZCB` | [Zca](../Zca/description.md) |
| `Zcmp` | `ISA_ZCMP` | [Zca](../Zca/description.md), seção 5 |
| `Zcmt` | `ISA_ZCMT` | [Zcmt](../Zcmt/description.md) |

## 4. Verificação

| Nível | Cobertura |
| :--- | :--- |
| Núcleo com `Zce` | Os testes do salto por tabela rodam com os quatro membros ligados |
| Membros | Cada um tem os seus testes por entidade e no núcleo |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
