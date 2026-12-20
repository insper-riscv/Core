# Codificador de Trace (E-Trace)

Este documento define o codificador de trace do núcleo, que transforma a [RHTI](RHTI.md) nos pacotes da E-Trace 2.1 (*Efficient Trace for RISC-V*) e é controlado pela *Trace Control Interface* 1.0.

## 1. Ligação

A entidade `trace_encoder` é instanciada pelo SoC ao lado do núcleo, quando `DBG_TRACE` está ligado.

| Porta | Ligação |
| :--- | :--- |
| `i_rhti` | `o_rhti` do núcleo |
| `o_stall` | `i_trace_stall` do núcleo |
| `i_address`, `i_write`, `i_data_in`, `o_data_out` | Barramento de registradores de 32 bits com endereço de palavra e leitura combinacional |
| `o_stream`, `i_ready` | Destino do trace, no `trace_stream_t` |

Cada pacote sai no envelope da *Unformatted Trace & Diagnostic Data Packet Encapsulation* 1.0: um byte com o comprimento da carga, o `srcID` de um byte quando `trTeInstSrcBits` é diferente de zero e a carga, com os bytes altos repetidos cortados.

## 2. Registradores

| Endereço | Registrador | Conteúdo |
| :--- | :--- | :--- |
| `0x000` | `trTeControl` | `Active`, `Enable`, `InstTracing`, `Empty`, `InstMode` (6), gatilhos, estouro, parada do hart, `InhibitSrc` e sincronização periódica |
| `0x004` | `trTeImpl` | Componente codificador, interface 1.0 e E-Trace 2.1 |
| `0x008` | `trTeInstFeatures` | Modos opcionais da seção 3, `SrcID` e `SrcBits` (0 ou 8) |
| `0x00C` e `0x01C` | `trTeInstFilters` e `trTeDataFilters` | Aplica o filtro 0 |
| `0x040` a `0x04C` | `trTs` | Carimbo de tempo, com `DBG_TRACE_TIME_BITS` diferente de 0 |
| `0x400` a `0x408` | Filtro 0 | Privilégio, causa, tipo de trap e os comparadores |
| `0x600` e `0x620` | Comparadores 0 e 1 | Faixa de endereço ou de `tval`, com os modos 0, 1 e 2 e o pedido de endereço |

Com `trTeActive` em zero o componente fica em reset. Os modos só mudam com o trace de instruções desligado.

## 3. Modos

| Bit de `trTeInstFeatures` | Modo | Hardware |
| :--- | :--- | :--- |
| 0 | Endereço sempre inteiro | Sempre |
| 1 | Exceção implícita | Sempre |
| 2 | Salto inferível em sequência | Sempre |
| 3 | Retorno implícito, com `irets` | `DBG_TRACE_RETURN_MODE` diferente de `NONE` |
| 4 | Preditor de desvios | `DBG_TRACE_BPRED_BITS` diferente de 0 |
| 5 | Cache de destinos | `DBG_TRACE_JTC_BITS` diferente de 0 |

No modo `PARTIAL` a pilha guarda os 16 bits baixos do endereço de retorno. No modo `COUNTER` ela não guarda endereço nenhum, e todo retorno com a contagem diferente de zero é inferido, o que supõe um programa bem comportado.

## 4. Início, fim e perda

1. Ao ligar o trace sai o pacote de apoio, e a primeira instrução sai num formato 3 de início.
2. Ao desligar, a última instrução qualificada é informada, e um pacote de apoio encerra o trace.
3. Com `trTeInstStallEna` o codificador para o hart antes de a fila encher.
4. Sem a parada, um pacote que não cabe se perde. Um pacote de apoio informa a perda, e o trace recomeça com uma sincronização.

Os formatos 3 levam o carimbo de tempo com `DBG_TRACE_TIME_BITS` e o contexto com `DBG_TRACE_CONTEXT_BITS`. O núcleo não tem fonte de contexto, e o campo sai em zero.

## 5. Decodificação

O `riscv-tools trace decode` reconstrói o caminho a partir do ELF. Sem `Zca`, a opção `address-lsb=2` informa o alinhamento, e a exceção implícita pede `trap-vector`.

## 6. Dados

Com `DBG_TRACE_DATA`, a porta `i_rhti_data` recebe `o_rhti_data`, e `trTeDataControl` liga o trace de dados, omite valores ou endereços e escolhe o endereço inteiro ou em diferença para o último acesso do mesmo tamanho.

| Acesso | `format` do pacote | Conteúdo |
| :--- | :--- | :--- |
| Load e store | 0 | Tamanho, valor inteiro e endereço |
| Load e store do `Zcmp` | 1 | O mesmo do load e do store |
| CSR | 2 | Número, valor lido e operando |

O envelope ganha o campo `type` de um bit, 0 nas instruções e 1 nos dados, que o decodificador recebe em `type-bits=1`. Os dois fluxos se unem pacote a pacote, com o de instruções na frente. Um acesso que não cabe na fila se perde. Depois que a fila de dados esvazia, um pacote de apoio com `dloss` informa a perda, e os endereços e valores seguintes voltam a ir inteiros. Com `trTeDataStallEna` o codificador para o hart antes disso.

## 7. Verificação

| Onde | O que confere |
| :--- | :--- |
| `CoreETrace`, `CoreETraceCounter`, `CoreETracePartial` | O caminho decodificado contra o RVFI em cada modo, com traps, interrupções e destino lento, nos três tipos de retorno implícito |
| `CoreETraceUser` | O caminho no modo usuário com instruções comprimidas |
| `CoreETraceFeatures` | A perda e a ressincronização, o filtro por faixa de endereços, o tempo e o contexto |
| `CoreETraceData`, `CoreETraceDataZcmp` | Endereço, tamanho e valor de cada acesso, inclusive os do `Zcmp`, as opções de só endereços, só valores e só dados, e a perda de dados informada |
| Testes por entidade | Pilha, preditor, cache, envelope, fila, filtro e registradores |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
