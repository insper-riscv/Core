# Extensão Zca: Implementação no Core

Este documento descreve como o Core busca e executa as instruções de 16 bits da `Zca`. O que o manual exige está em [instructions.md](instructions.md). As extensões que dependem dela têm documentos próprios: [Zcb](../Zcb/description.md), [Zcmop](../Zcmop/description.md) e [Zcmp](../Zcmp/description.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 28, "Zc*" Extension for Code Size Reduction, seção 28.5 (Zca), versão 1.0.0; formas do capítulo 27 ("C"), versão 2.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante do `config_pkg` | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZCA` | `false` | Alinhador na busca, descompressor no estágio ID, PC de 2 em 2 e bit `C` do `misa` |

Sem `F` nem `D` no Core, a `Zca` contém toda a extensão `C`, por isso o bit `C` do `misa` a acompanha. Com `ISA_ZCA = false`, o alinhador e o descompressor não existem na elaboração e o núcleo é o de antes.

## 3. Estrutura

| Etapa | Entidade | Função |
| :--- | :--- | :--- |
| IF | `fetch_aligner` | Monta a instrução a partir da palavra lida e de meia palavra guardada |
| ID | `zc_decompressor` | Converte a instrução de 16 bits na de 32 equivalente |
| EX | `fetch_access` | Junta as permissões das duas palavras de uma instrução partida |

## 4. Busca no Estágio IF

As memórias de instrução continuam entregando palavras alinhadas de 32 bits.

| `pc[1]` | Meia palavra guardada | Instrução | Palavra lida |
| :--- | :--- | :--- | :--- |
| 0 | não usada | começa na palavra lida | a do `pc` |
| 1 | válida, 16 bits | a guardada | nenhuma é necessária |
| 1 | válida, 32 bits | guardada mais a metade baixa da palavra lida | a seguinte |
| 1 | inválida | incompleta: bolha, e a metade alta é guardada | a do `pc` |

Código sequencial não perde ciclos. Só um desvio para um endereço múltiplo de 2 e não de 4 gasta um ciclo a mais, curta ou longa a instrução, para que a decisão de parar o PC não dependa da palavra lida. Todo redirecionamento do PC descarta a meia palavra, inclusive o do `FENCE.I` e a repetição de uma falha da cache de instruções. Uma instrução partida pode cruzar duas linhas da cache, e cada metade é uma busca comum.

## 5. Decodificação no Estágio ID

O descompressor converte a instrução antes do decodificador mestre. Uma codificação reservada, ou de uma extensão desligada, vira uma palavra que nenhum decodificador reivindica, e o núcleo gera instrução ilegal.

## 6. Desvios e Exceções

| Item | Comportamento |
| :--- | :--- |
| Alvo de desvio e salto | Múltiplo de 2; a causa 0 não existe |
| `mepc` e `mnepc` | O bit 1 é gravável |
| Ligação de `jal` e `jalr` | `pc + 2` numa instrução de 16 bits |
| Falha de acesso numa instrução partida | Causa 1, se uma das duas palavras não é executável ou é negada pela PMP, com `mtval` no endereço da primeira parte que falhou |

## 7. Trace

O campo `insn` do registro RVFI traz a instrução como foi buscada, a de 16 bits estendida com zeros. A classe da instrução usada para preencher os campos de registradores e memória sai da instrução equivalente.

## 8. Verificação

| Nível | Cobertura |
| :--- | :--- |
| Entidade `zc_decompressor` | As 49152 palavras de 16 bits contra um modelo de referência escrito a partir do manual |
| Entidade `fetch_aligner` | Fluxo aleatório de instruções de 16 e 32 bits com saltos, falhas da memória e paradas |
| Prova formal `fetch_aligner_props.sv` | A instrução entregue é a da memória no PC, por indução |
| Prova formal `fetch_guard_props.sv` | As duas palavras de uma instrução partida passam pela PMP e pelo mapa |
| Núcleo | Instruções partidas, ligação, alvos de 2 bytes e exceções, na memória direta e atrás da cache |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
