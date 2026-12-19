# Extensão Zcmt: Instruções

Capítulo 28 do manual (["Zc*" Extension for Code Size Reduction](https://docs.riscv.org/reference/isa/v20260120/unpriv/zc.html)).

Este documento reúne o que o manual do RISC-V exige da extensão `Zcmt` (salto por tabela). A fonte é o manual de ISA não privilegiada v20260120, seções 28.10 e 28.14. A `Zcmt` exige a `Zca` e a `Zicsr`. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

O programa guarda numa tabela de 256 palavras, na memória de instruções, os endereços de funções muito chamadas. Uma instrução de 16 bits escolhe uma entrada da tabela e salta para ela, no lugar de `j`, `jal` ou do par `auipc` e `jalr`. O CSR `jvt` guarda o endereço da tabela.

## 2. Codificação

| Instrução | Bits [15:10] | Bits [9:2] | Bits [1:0] | Condição |
| :--- | :--- | :--- | :--- | :--- |
| `cm.jt index` | `101000` | `index` | `10` | `index` < 32 |
| `cm.jalt index` | `101000` | `index` | `10` | `index` >= 32 |

O espaço é o de `c.fsdsp`, e por isso a `Zcmt` não coexiste com a `Zcd`.

## 3. CSR jvt

| Item | Valor |
| :--- | :--- |
| Endereço | `0x017` |
| Acesso | Leitura e escrita, também no modo U |
| Bits [XLEN-1:6] | `base`, WARL: o endereço da tabela, sempre múltiplo de 64 |
| Bits [5:0] | `mode`, WARL: `000000` é o modo de tabela de saltos, os demais são reservados |

## 4. Semântica

O endereço da entrada é a base mais o índice vezes o tamanho da palavra.

116487
\text{entrada} = \text{jvt.base} + 4 \cdot \text{index}
116487

A instrução lê a palavra nesse endereço e salta para ela com o bit 0 zerado. `cm.jalt` também grava `pc + 2` em `ra`.

### 4.1. Busca da Entrada

| Regra do manual | Consequência |
| :--- | :--- |
| A entrada é uma extensão da própria instrução | A execução faz duas buscas de instrução, e as duas exigem permissão de execução. A permissão de leitura não importa |
| Escrita na tabela | Só é vista pela busca depois de um `fence.i` |
| Exceção em qualquer das buscas | `mepc` é o endereço da instrução de salto, `mcause` é o do tipo de falha e `mtval` é o endereço da busca que falhou |
| Ordem de bytes | A dos dados, que no Core é `little-endian` como a da instrução |

## 5. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 28 | 28.10 | Zcmt |
| 28 | 28.14 | Table Jump Overview |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
