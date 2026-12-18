# Extensão Zcmop: Instruções

Capítulo 9 do manual (["Zimop" Extension for May-Be-Operations](https://docs.riscv.org/reference/isa/v20260120/unpriv/zimop.html)), seção 9.1.

A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

A `Zcmop` define oito operações de 16 bits reservadas para uso futuro, `c.mop.n`, com `n` ímpar de 1 a 15. Uma extensão posterior pode redefini-las para ler `x[n]`.

## 2. Codificação

`c.mop.n` ocupa a codificação reservada de `c.lui` com imediato zero e `rd = xn`.

| Bits | [15:13] | [12:11] | [10:8] | [7] | [6:2] | [1:0] |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Valor | `011` | `00` | `n[3:1]` | `1` | `00000` | `01` |

## 3. Semântica

Sem outra extensão que a redefina, `c.mop.n` não escreve registrador nem memória.

## 4. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 9 | 9.1 | "Zcmop" Compressed May-Be-Operations Extension, Version 1.0 |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
