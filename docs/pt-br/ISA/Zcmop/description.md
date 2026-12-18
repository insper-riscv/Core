# Extensão Zcmop: Implementação no Core

Este documento descreve como o Core executa as instruções da `Zcmop`, que depende da [Zca](../Zca/description.md). O que o manual exige está em [instructions.md](instructions.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 9, "Zimop", seção 9.1 (Zcmop), versão 1.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante do `config_pkg` | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZCMOP` | `false` | Liga `c.mop.n` no descompressor; exige `ISA_ZCA` |

## 3. Execução

O descompressor (`zc_decompressor`, estágio ID) transforma `c.mop.n` em `addi x0, x0, 0`: não escreve registrador nem memória, não gera exceção e leva um ciclo. Sem `ISA_ZCMOP`, a codificação é uma instrução ilegal.

## 4. Verificação

| Nível | Cobertura |
| :--- | :--- |
| Entidade `zc_decompressor` | As oito codificações e as vizinhas reservadas contra o modelo de referência |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
