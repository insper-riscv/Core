# Extensão Smepmp: Implementação no Core

Este documento descreve como o Core implementa a `Smepmp` sobre a [Smpmp](../Smpmp/description.md). O que o manual exige está em [instructions.md](instructions.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 6, "Smepmp", versão 1.0 |
| Fonte | Volume II do manual do RISC-V (arquitetura privilegiada) |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante do `config_pkg` | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_SMEPMP` | `false` | Liga o `mseccfg` e a tabela de `MML`; exige `PRIV_PMP_ENTRIES` maior que zero |

## 3. Estrutura

| Etapa | Entidade | Função |
| :--- | :--- | :--- |
| EX | `csr_mseccfg_bank` | Guarda `MML`, `MMWP` e `RLB`; instanciado pelo `csr_pmp_bank` |
| EX | `csr_pmp_bank` | Aplica `RLB` às travas, aceita `RW = 01` com `MML` e recusa as regras travadas com execução |
| ID e MEM | `pmp_check` e `pmp_mml` | Conferem cada acesso com `MML` e `MMWP` |

Com `MML` ou `MMWP` em 1, os acessos a dados do modo M passam a ser conferidos, o que acrescenta um ciclo a cada um. A escrita no `mseccfg` segura a instrução seguinte em ID, para a busca dela já ser conferida com o valor novo.

## 4. Verificação

| Nível | Cobertura |
| :--- | :--- |
| Entidade `pmp_mml` | Os 256 campos `pmpcfg` nos dois modos e três acessos |
| Entidade `pmp_check` | Entradas, endereços e `mseccfg` sorteados contra um modelo do manual |
| Entidades dos bancos | Bits que não voltam a 0, `RLB`, escritas recusadas e `RW = 01` |
| Formal | `pmp_check` contra a tabela do manual e as travas do banco (`formal/pmp_smepmp_*_props.sv`) |
| Núcleo contra o Spike | `tests/priv/smepmp.S`: os 16 valores de `LRWX` em M e U, para load, store e busca, regras de escrita e `MMWP` |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
