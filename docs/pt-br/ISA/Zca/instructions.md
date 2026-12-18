# Extensão Zca: Instruções

Capítulo 28 do manual (["Zc*" Extension for Code Size Reduction](https://docs.riscv.org/reference/isa/v20260120/unpriv/zc.html)).

Este documento reúne o que o manual do RISC-V exige da extensão `Zca` no RV32. A fonte é o manual de ISA não privilegiada v20260120. A implementação no Core está em [description.md](description.md).

## 1. Visão Geral

As instruções comprimidas têm 16 bits e cada uma equivale a uma instrução de 32 bits. Os bits [1:0] diferentes de `11` marcam uma instrução de 16 bits. Com elas, as instruções ficam alinhadas a 2 bytes (`IALIGN` 16) e uma instrução de 32 bits pode começar no meio de uma palavra. A `Zca` reúne as formas inteiras da extensão `C`.

## 2. Codificação

| Instrução | [1:0] | [15:13] | Equivale a | Codificação reservada |
| :--- | :--- | :--- | :--- | :--- |
| `c.addi4spn` | 00 | 000 | `addi rd', x2, imm` | imediato zero |
| `c.lw` | 00 | 010 | `lw rd', imm(rs1')` |  |
| `c.sw` | 00 | 110 | `sw rs2', imm(rs1')` |  |
| `c.addi`, `c.nop` | 01 | 000 | `addi rd, rd, imm` |  |
| `c.jal` | 01 | 001 | `jal x1, imm` |  |
| `c.li` | 01 | 010 | `addi rd, x0, imm` |  |
| `c.addi16sp` | 01 | 011 | `addi x2, x2, imm` | imediato zero |
| `c.lui` | 01 | 011 | `lui rd, imm` | imediato zero |
| `c.srli`, `c.srai`, `c.slli` | 01 e 10 | 100 e 000 | deslocamento por imediato | bit 5 do deslocamento em 1 |
| `c.andi`, `c.sub`, `c.xor`, `c.or`, `c.and` | 01 | 100 | a operação de mesmo nome |  |
| `c.j` | 01 | 101 | `jal x0, imm` |  |
| `c.beqz`, `c.bnez` | 01 | 110 e 111 | `beq`, `bne` contra `x0` |  |
| `c.lwsp` | 10 | 010 | `lw rd, imm(x2)` | `rd = x0` |
| `c.swsp` | 10 | 110 | `sw rs2, imm(x2)` |  |
| `c.jr`, `c.jalr` | 10 | 100 | `jalr x0`, `jalr x1` | `c.jr` com `rs1 = x0` |
| `c.mv`, `c.add` | 10 | 100 | `add` |  |
| `c.ebreak` | 10 | 100 | `ebreak` |  |

Os registradores com apóstrofo são `x8` a `x15`.

## 3. Regras

A palavra de 16 bits toda em zero é ilegal. O endereço de ligação de `c.jal` e `c.jalr` é o `pc + 2`. Os saltos e desvios aceitam alvos múltiplos de 2, e a exceção de endereço de instrução desalinhado não ocorre.

## 4. Referências

| Capítulo | Seção | Título |
| :--- | :--- | :--- |
| 27 | 27 | "C" Extension for Compressed Instructions, Version 2.0 |
| 28 | 28.5 | Zca |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
