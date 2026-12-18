# Extensão Zcb: Implementação no Core

Este documento descreve como o Core executa as instruções da `Zcb`, que depende da [Zca](../Zca/description.md). O que o manual exige está em [instructions.md](instructions.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 28, "Zc*", seção 28.8 (Zcb), versão 1.0.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante do `config_pkg` | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZCB` | `false` | Liga as formas do `Zcb` no descompressor; exige `ISA_ZCA` |

Algumas formas dependem de outra extensão: `c.mul` exige `ISA_ZMMUL`, e `c.sext.b`, `c.zext.h` e `c.sext.h` exigem `ISA_ZBB`. Sem ela, a forma é uma instrução ilegal.

## 3. Execução

Não há hardware próprio além do descompressor (`zc_decompressor`, estágio ID): cada forma vira a instrução de 32 bits equivalente e segue o caminho dela, com o mesmo custo em ciclos.

## 4. Verificação

| Nível | Cobertura |
| :--- | :--- |
| Entidade `zc_decompressor` | Todas as palavras de 16 bits contra o modelo de referência |
| Núcleo | Programa com as formas do `Zcb`, na memória direta e atrás da cache |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
