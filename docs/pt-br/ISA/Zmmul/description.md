# Zmmul: Implementação no Core

Este documento descreve como o Core executa as instruções da `Zmmul`. O que o manual exige está em [instructions.md](instructions.md). O decodificador, a unidade de execução, a parada do pipeline e a fusão de pares são compartilhados com a `M` e estão em [M](../M/description.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 11, M Extension, seção 11.1.3 (Zmmul, versão 1.0) |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZMMUL` | `false` | Instancia o decodificador e o multiplicador, sem o divisor (4 instruções) |

O divisor só é instanciado com `ISA_M`, de modo que `ISA_ZMMUL = true` com `ISA_M = false` dá o perfil sem divisão. `ISA_M` exige `ISA_ZMMUL`, e os nomes de perfil nunca trazem as duas extensões juntas (ver o [README](../../../../README.md)).

## 3. Decodificação sem Divisão

O parâmetro de divisão do decodificador recebe o valor de `ISA_M`. Sem divisão, só os `funct3` com o bit 2 em zero são reivindicados, ou seja, as quatro multiplicações. Uma instrução com `funct7 = 0000001` e `funct3` de divisão não é reivindicada, e a unidade de controle a marca como ilegal. O restante da decodificação está em [M](../M/description.md).

## 4. Multiplicadores

A constante `MUL_IMPL` escolhe o multiplicador, e os circuitos, os ciclos de cada um e a extensão dos operandos para 33 bits estão na seção 5.1 de [M](../M/description.md). A `Zmmul` usa os mesmos, com os mesmos parâmetros.

## 5. Parada do Pipeline

Os ciclos de parada são a latência do multiplicador mais um, e a lógica de parada está em [M](../M/description.md).

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
