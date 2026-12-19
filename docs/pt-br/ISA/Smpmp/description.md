# Smpmp: implementação no Core

Este documento descreve a proteção de memória física do Core. A quantidade de entradas é a constante `PRIV_PMP_ENTRIES` do `config_pkg`, que vale 0 (padrão), 16 ou 64 e exige `ISA_ZICSR` quando não é zero. A [Smepmp](../Smepmp/description.md) acrescenta o `mseccfg`, com que o modo M também fica sujeito às entradas.

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Volume e seção | II, seção 3.7, Physical Memory Protection |
| Fonte | Manual do RISC-V, arquitetura privilegiada, versão 20260120 |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. CSRs

| CSR | Endereços | Comportamento |
| :--- | :--- | :--- |
| `pmpcfg0` a `pmpcfg15` | `0x3A0` a `0x3AF` | Um byte por entrada, com os bits 6 e 5 em zero e `W` só com `R` |
| `pmpaddr0` a `pmpaddr63` | `0x3B0` a `0x3EF` | Os bits 33 a 2 do endereço, com granularidade de 4 bytes |

As entradas além de `PRIV_PMP_ENTRIES` leem zero e ignoram a escrita. Uma entrada com `L` ligado ignora a escrita até o reset, e um `TOR` travado trava também o `pmpaddr` anterior.

## 3. Regras de acesso

A entrada de menor número que casa decide. O modo máquina passa por uma entrada sem `L` e por um endereço que nenhuma entrada casa, e o modo usuário precisa do bit `R`, `W` ou `X` da entrada que casa. Uma falha gera as exceções de falha de acesso.

| Acesso | Causa | `mtval` |
| :--- | :--- | :--- |
| Busca de instrução | 1 | PC da instrução, ou o endereço da segunda palavra quando só ela é negada |
| Load | 5 | endereço da palavra negada |
| Store | 7 | endereço da palavra negada |

Um acesso desalinhado que cruza palavras é conferido palavra por palavra. Se a primeira passa e a segunda não, a primeira parte de um store já foi escrita, o que o manual permite.

## 4. Onde a conferência acontece

| Caminho | Estágio | Custo |
| :--- | :--- | :--- |
| Busca | ID, sobre o PC registrado em `IF/ID`, com o resultado levado a EX | nenhum ciclo |
| Dados | MEM, sobre o endereço registrado | um ciclo por acesso, e dois num acesso que cruza palavras |

O ciclo a mais dos dados só existe quando o acesso pode ser negado, ou seja, no modo usuário (ou com `MPRV`) ou com alguma entrada travada ligada. Uma instrução que escreve num CSR da PMP segura a instrução em ID até a escrita valer, então a busca seguinte já é conferida com os valores novos. O estágio IF não participa.

## 5. Limites

1. A busca é conferida depois de lida da memória, então um salto para uma região negada ainda lê o endereço.
2. Uma instrução de 32 bits em endereço múltiplo de 2 e não de 4 ocupa duas palavras, e o `pmp_fetch` confere as duas com um segundo verificador, o que custa área quando há `ISA_ZCA`.

## 6. Verificação

O alvo `make test-priv` compara com o Spike as regras de casamento, prioridade, travas, `MPRV` e acessos que cruzam palavras. As provas `formal/pmp_check_props.sv`, `formal/pmp_bank_props.sv` e `formal/fetch_guard_props.sv` cobrem a decisão do acesso, as travas e a busca das duas palavras.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
