# Zca, Zcb e Zcmop: Instruções

Capítulos "C" e "Zc*" do manual da ISA não privilegiada (versão 20260120). A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

As instruções comprimidas têm 16 bits e cada uma equivale a uma instrução de 32 bits. Os bits [1:0] diferentes de `11` marcam uma instrução de 16 bits. Com elas, as instruções ficam alinhadas a 2 bytes (`IALIGN` 16) e uma instrução de 32 bits pode começar no meio de uma palavra.

| Extensão | Conteúdo | Exige |
| :--- | :--- | :--- |
| `Zca` | As formas inteiras da extensão `C` | nenhuma |
| `Zcb` | Mais loads, stores e operações curtas | `Zca` |
| `Zcmop` | As 8 operações `c.mop.n` | `Zca` |

## 2. Zca

| Instrução | Equivale a | Codificação reservada |
| :--- | :--- | :--- |
| `c.addi4spn` | `addi rd', x2, imm` | imediato zero |
| `c.lw`, `c.sw` | `lw`, `sw` sobre `x8` a `x15` | |
| `c.addi`, `c.li` | `addi` | |
| `c.addi16sp` | `addi x2, x2, imm` | imediato zero |
| `c.lui` | `lui` | imediato zero |
| `c.srli`, `c.srai`, `c.slli` | deslocamento por imediato | bit 5 do deslocamento em 1 no RV32 |
| `c.andi`, `c.sub`, `c.xor`, `c.or`, `c.and` | a operação de mesmo nome | |
| `c.jal`, `c.j` | `jal x1`, `jal x0` | |
| `c.beqz`, `c.bnez` | `beq`, `bne` contra `x0` | |
| `c.lwsp`, `c.swsp` | `lw`, `sw` sobre `x2` | `c.lwsp` com `rd = x0` |
| `c.jr`, `c.jalr` | `jalr x0`, `jalr x1` | `c.jr` com `rs1 = x0` |
| `c.mv`, `c.add` | `add` | |
| `c.ebreak` | `ebreak` | |

A palavra de 16 bits toda em zero é ilegal. O endereço de ligação de `c.jal` e `c.jalr` é o `pc + 2`.

## 3. Zcb

| Instrução | Equivale a | Exige |
| :--- | :--- | :--- |
| `c.lbu`, `c.lhu`, `c.lh`, `c.sb`, `c.sh` | o load ou store de mesmo nome | |
| `c.zext.b` | `andi rd, rd, 255` | |
| `c.not` | `xori rd, rd, -1` | |
| `c.mul` | `mul` | `Zmmul` |
| `c.sext.b`, `c.zext.h`, `c.sext.h` | a instrução de mesmo nome | `Zbb` |

## 4. Zcmop

`c.mop.n`, com `n` ímpar de 1 a 15, ocupa a codificação reservada de `c.lui` com imediato zero e `rd = xn`. Sem outra extensão que a redefina, não escreve registrador nem memória.

## 5. Zcmp

| Instrução | O que faz |
| :--- | :--- |
| `cm.push {rlist}, -adj` | Guarda `ra` e os registradores `s` da lista na pilha e baixa `sp` de `adj` |
| `cm.pop {rlist}, adj` | Restaura os registradores e sobe `sp` de `adj` |
| `cm.popret {rlist}, adj` | Como `cm.pop`, depois `ret` |
| `cm.popretz {rlist}, adj` | Como `cm.pop`, depois `a0 = 0` e `ret` |
| `cm.mva01s r1s, r2s` | `a0 = s_r1s` e `a1 = s_r2s` |
| `cm.mvsa01 r1s, r2s` | `s_r1s = a0` e `s_r2s = a1`; `r1s` e `r2s` diferentes |

A lista (`rlist` de 4 a 15) tem `ra` e `s0` a `s_n` (`rlist` 15 inclui `s0` a `s11`). O ajuste `adj` é 16, 32, 48 ou 64 conforme o tamanho da lista, mais 0, 16, 32 ou 48 (`spimm`). Na pilha, `ra` fica no menor endereço e o `s` de maior número no topo, junto ao `sp` antigo. As codificações ficam no espaço de `c.fsdsp`, que o `Zcd` ocupa, então o `Zcmp` não convive com o `D`.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
