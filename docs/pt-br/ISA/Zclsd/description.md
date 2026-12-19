# Extensão Zclsd: Implementação no Core

Este documento descreve como o Core executa as formas de 16 bits do `ld` e do `sd`. O que o manual exige está em [instructions.md](instructions.md).

## 1. Configuração

| Constante do `config_pkg` | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZCLSD` | `false` | Liga as quatro formas no descompressor; exige `ISA_ZILSD` e `ISA_ZCA` |

## 2. Estrutura

A `Zclsd` não tem entidade própria. O `zc_decompressor` expande as quatro formas em `ld` e `sd` de 32 bits, que seguem pelo sequenciador da [Zilsd](../Zilsd/description.md).

## 3. Verificação

| Nível | Cobertura |
| :--- | :--- |
| Entidade `zc_decompressor` | As 49152 palavras de 16 bits contra o modelo de referência, com a extensão ligada |
| Núcleo contra o Spike | `tests/priv/pairs.S`: as quatro formas, deslocamentos máximos e `c.sdsp` com `x0` |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
