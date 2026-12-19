# Sinais do Hart para o Codificador de Trace (RHTI)

Este documento define o que o núcleo entrega ao codificador de trace, na interface RHTI 1.0 (*RISC-V Hart to Trace Encoder Interface*). A E-Trace e a N-Trace usam os mesmos sinais.

## 1. Portas e Parâmetros

| Item | Regra |
| :--- | :--- |
| `o_rhti` | Interface de instruções, do tipo `rhti_instr_t`, com no máximo um evento por ciclo |
| `o_rhti_data` | Interface de dados na forma unificada, do tipo `rhti_data_t` |
| `DBG_TRACE = false` | As duas portas ficam em `RHTI_INSTR_NONE` e `RHTI_DATA_NONE`, sem lógica nem registrador |
| `DBG_TRACE_DATA = false` | `o_rhti_data` fica em `RHTI_DATA_NONE` |

O generic `rvfi_trace` é independente e liga só o [registro RVFI](TRACE.md).

## 2. Eventos

Um evento é uma retirada, uma exceção ou uma interrupção. Os três saem na ordem do programa, quando a instrução chega ao estágio WB.

| Campo | Retirada | Exceção | Interrupção |
| :--- | :--- | :--- | :--- |
| `iretire` | `'1'` | `'0'` | `'0'` |
| `itype` | Tipo da instrução (seção 3) | 1 | 2 |
| `iaddr` | Endereço da instrução | Endereço da instrução que a gerou | Endereço da instrução interrompida |
| `ilastsize` | `'0'` com 16 bits e `'1'` com 32 | Tamanho da instrução que a gerou | Tamanho da instrução interrompida |
| `priv` | Modo da instrução | Modo da instrução | Modo interrompido |
| `cause` | Zero | Causa do trap | Causa do trap |
| `tval` | Zero | Valor do trap | Zero |

`ECALL` e `EBREAK` geram a exceção sem retirar. Uma instrução do `Zcmp` e um par da `Zilsd` ou da `Zclsd` retiram uma vez, na última micro-operação.

No modo de depuração não há evento nenhum: a parada não sai como interrupção, e as instruções entregues pelo *Debug Module* não saem na RHTI nem no registro RVFI.

## 3. Tipo da Instrução

O `itype` tem 4 bits. Um registrador de ligação é `x1` ou `x5`.

| Valor | Instrução | Condição |
| :--- | :--- | :--- |
| 0 | Qualquer outra | |
| 3 | `MRET`, `SRET`, `MNRET` | |
| 4 e 5 | Desvio condicional | Não tomado e tomado |
| 8 | `JALR` | Chamada com o destino num registrador |
| 9 | `JAL`, `JALR` com base `x0`, `cm.jalt` | Destino de ligação |
| 10 | `JALR` | `rd` é `x0` e a base não é de ligação |
| 11 | `JAL`, `JALR` com base `x0`, `cm.jt` | `rd` é `x0` |
| 12 | `JALR` | Troca de corrotina, com os dois registradores de ligação e diferentes |
| 13 | `JALR`, `cm.popret`, `cm.popretz` | Retorno, com a base de ligação e `rd` sem ligação |
| 14 | `JALR` | `rd` sem ligação e diferente de `x0`, base sem ligação |
| 15 | `JAL`, `JALR` com base `x0` | `rd` sem ligação e diferente de `x0` |

## 4. Salto Inferível em Sequência

`sijump` vale `'1'` quando o `itype` é 8, 10, 12 ou 14 e a base do salto é o destino do `lui`, `auipc` ou `c.lui` retirado imediatamente antes, sem trap entre os dois.

## 5. Dados

| Acesso | `dtype` | `daddr` | `data` |
| :--- | :--- | :--- | :--- |
| Load | 0 | Endereço efetivo | Valor lido, no tamanho do acesso |
| Store | 1 | Endereço efetivo | Valor escrito, no tamanho do acesso |
| Load e store do `Zcmp` e dos pares da `Zilsd` e da `Zclsd` | 2 e 3 | Endereço de cada micro-operação | Valor da micro-operação |
| Acesso a CSR | 4, 5 e 6 | Número do CSR | Operando na metade baixa e valor lido na alta |

O dado de um load ou store sai no ciclo da retirada. Os acessos de uma instrução do `Zcmp` e o primeiro acesso de um par saem um a um antes da retirada dela, com os campos da instrução válidos e `iretire` em `'0'`. A instrução que gera uma exceção não entrega o próprio acesso.

## 6. Campos sem Origem no Núcleo

| Campo | Valor |
| :--- | :--- |
| `ctx` e `ctype` | Zero, sem contexto a informar |
| `trigger` | Zero: a `Sdtrig` só tem a ação de exceção e a de entrar no modo de depuração, e não as de trace (2, 3 e 4) |
| `trcstate` | 1 (`DEBUG`) enquanto o hart está no modo de depuração, e 0 fora dele |
| `timestamp` | Os 48 bits baixos da porta `i_mtime` |

## 7. Verificação

| Onde | O que confere |
| :--- | :--- |
| Todo teste do núcleo, menos o `trace_off` | O `runner.py` liga `DBG_TRACE`, o RVFI e `CHECK_RHTI`: cada evento contra o registro RVFI do mesmo ciclo, com o tipo refeito da codificação |
| `CoreRhtiUser` | O modo usuário com instruções comprimidas |
| Testes por entidade | A classificação de cada tipo de instrução |
| `CoreTraceIntegration` | Os pares, o modo de depuração e os dois tipos de disparo da `Sdtrig` |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
