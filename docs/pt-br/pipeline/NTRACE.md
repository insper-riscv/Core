# Codificador de Trace (N-Trace)

Este documento define o que o codificador de trace entrega com `DBG_TRACE_FORMAT = NTRACE`, na N-Trace 1.0 (*RISC-V N-Trace*). A entidade, as portas, os registradores, a fila e os filtros são os do codificador da [E-Trace](ETRACE.md).

## 1. Modos

| `trTeInstMode` | Modo | Desvios condicionais |
| :--- | :--- | :--- |
| 3 | `BTM` | Uma mensagem por desvio tomado |
| 6 | `HTM` | Um bit por desvio no histórico |

## 2. Mensagens

| `TCODE` | Mensagem | Quando sai |
| :--- | :--- | :--- |
| 9 | `ProgTraceSync` | Começo do trace e volta depois de uma perda |
| 3 e 4 | `DirectBranch` e `IndirectBranch` | Desvio tomado em `BTM`; salto por registrador e trap |
| 28 | `IndirectBranchHist` | Salto por registrador e trap em `HTM` |
| 11, 12 e 29 | Versões `Sync` | A primeira mensagem de desvio depois de vencido o intervalo de sincronização |
| 27 | `ResourceFull` | Histórico ou contador de instruções cheio, e histórico repetido |
| 30 | `RepeatBranch` | Mensagens de desvio idênticas seguidas |
| 33 | `ProgTraceCorrelation` | Fim do trace |
| 8 | `Error` | Mensagem que não coube na fila |
| 2 | `Ownership` | Privilégio, com `trTeContext` ligado |

## 3. Otimizações

| Bit de `trTeInstFeatures` | Otimização |
| :--- | :--- |
| 2 | Salto inferível em sequência |
| 3 | Retorno implícito, com a pilha de `DBG_TRACE_RETURN_STACK` até 32 níveis |
| 8 | Histórico repetido |
| 9 | Registro de todos os saltos diretos |
| 10 | Bits altos do endereço cortados pelo sinal |

## 4. Verificação

`CoreNTrace` compara o caminho decodificado pelo `riscv-tools` com o RVFI em `BTM` e `HTM`, com cada otimização, traps e interrupções.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
