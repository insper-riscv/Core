# Smpmp: Requisitos

Manual privilegiado, seção 3.7 ([Physical Memory Protection](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html#pmp)).

Este documento reúne o que o manual do RISC-V exige da proteção de memória física. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

Cada entrada tem um byte de configuração em um `pmpcfg` e um endereço em um `pmpaddr`, com os bits 33 a 2 do endereço físico no RV32. Há até 64 entradas. Não há instruções novas: tudo passa pelas instruções CSR.

## 2. Byte de Configuração

| Bits | Campo | Significado |
| :--- | :--- | :--- |
| 7 | `L` | Trava a entrada até o reset e faz a regra valer também no modo máquina |
| 6:5 | 0 | Reservado |
| 4:3 | `A` | `OFF` (0), `TOR` (1), `NA4` (2) ou `NAPOT` (3) |
| 2 | `X` | Busca permitida |
| 1 | `W` | Escrita permitida; reservado sem `R` |
| 0 | `R` | Leitura permitida |

## 3. Casamento e Prioridade

`TOR` casa os endereços a partir do `pmpaddr` da entrada anterior (zero na entrada 0) até antes do seu. `NAPOT` codifica o tamanho da região nos uns finais do `pmpaddr`. A entrada de menor número que casa algum byte do acesso decide, e o acesso falha se ela não cobre todos os bytes. Sem entrada que case, o modo máquina passa e os demais falham, quando há ao menos uma entrada implementada.

## 4. Falhas

Uma busca negada gera a causa 1, um load a causa 5 e um store a causa 7. Uma instrução ou um acesso dividido em partes pode ser conferido parte por parte, e `mtval` recebe o endereço da parte que falhou.

## 5. Referências

| Volume | Seção | Título |
| :--- | :--- | :--- |
| II | 3.7.1 | Physical Memory Protection CSRs |
| II | 3.7 | Physical Memory Protection |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
