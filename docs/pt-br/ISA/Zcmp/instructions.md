# Extensão Zcmp: Instruções

Capítulo 28 do manual (["Zc*" Extension for Code Size Reduction](https://docs.riscv.org/reference/isa/v20260120/unpriv/zc.html)), seção 28.9.

Este documento reúne o que o manual do RISC-V exige da extensão `Zcmp` no RV32. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

A `Zcmp` faz o prólogo e o epílogo de funções e dois movimentos de registradores com instruções de 16 bits. As codificações ficam no espaço de `c.fsdsp`, que a `Zcd` ocupa, então a `Zcmp` não convive com a `D`.

## 2. Codificação

Todas ficam no quadrante `10`.

| Instrução | [15:13] | [12:8] | O que faz |
| :--- | :--- | :--- | :--- |
| `cm.push {rlist}, -adj` | `101` | `11000` | Guarda `ra` e os registradores `s` da lista na pilha e baixa `sp` de `adj` |
| `cm.pop {rlist}, adj` | `101` | `11010` | Restaura os registradores e sobe `sp` de `adj` |
| `cm.popretz {rlist}, adj` | `101` | `11100` | Como `cm.pop`, depois `a0 = 0` e `ret` |
| `cm.popret {rlist}, adj` | `101` | `11110` | Como `cm.pop`, depois `ret` |
| `cm.mvsa01 r1s, r2s` | `101` | `011` + `r1s'[2:1]` | `s_r1s = a0` e `s_r2s = a1`, com `r1s` e `r2s` diferentes (bits [6:5] = `01`) |
| `cm.mva01s r1s, r2s` | `101` | `011` + `r1s'[2:1]` | `a0 = s_r1s` e `a1 = s_r2s` (bits [6:5] = `11`) |

## 3. Lista de Registradores e Pilha

A lista (`rlist` de 4 a 15) tem `ra` e `s0` a `s_n` (`rlist` 15 inclui `s0` a `s11`). O ajuste `adj` é 16, 32, 48 ou 64 conforme o tamanho da lista, mais 0, 16, 32 ou 48 (`spimm`). Na pilha, `ra` fica no menor endereço e o `s` de maior número no topo, junto ao `sp` antigo.

## 4. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 28 | 28.9 | Zcmp |
| 28 | 28.13 | PUSH/POP register instructions |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
