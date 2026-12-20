# Sdtrig: implementação no Core

Este documento descreve os gatilhos de depuração do Core. A extensão é ligada pela constante `ISA_SDTRIG` do `config_pkg` (padrão `false`), exige `ISA_ZICSR` e pede `DBG_TRIGGERS` maior que zero. Desligada, ela não gera lógica e os CSRs dela são ilegais.

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Especificação | *RISC-V Debug Specification* 1.0, capítulo "Sdtrig" |
| Requisitos | [instructions.md](instructions.md) |

## 2. Gatilhos

Um gatilho é uma condição que, quando casa, impede a instrução de executar e dispara uma ação. O `tselect` escolhe o gatilho, e cada índice aceita só o seu tipo ou o tipo 15 (desligado).

| Índice | Tipo | Condição |
| :--- | :--- | :--- |
| 0 a `DBG_TRIGGERS` - 1 | `mcontrol6` | PC da instrução, ou endereço de um load ou store |
| `DBG_TRIGGERS` | `icount` | Número de instruções executadas |
| `DBG_TRIGGERS` + 1 | `itrigger` | Interrupção tomada com causa escolhida em `tdata2` |
| `DBG_TRIGGERS` + 2 | `etrigger` | Exceção tomada com causa escolhida em `tdata2` |

A ação 0 gera a exceção de breakpoint (causa 3), com `mtval` no PC para a execução e no endereço efetivo para load e store. A ação 1 entra no modo de depuração com `dcsr.cause` igual a 2, e só existe com `ISA_SDEXT` e num gatilho com `dmode`.

## 3. Comparação de `mcontrol6`

| Campo | Comportamento |
| :--- | :--- |
| `match` 0 | Igual a `tdata2` |
| `match` 1 | Faixa em potência de 2 codificada em `tdata2` (NAPOT) |
| `match` 2 | Maior ou igual a `tdata2`, sem sinal |
| `match` 3 | Menor que `tdata2`, sem sinal |
| `match` 4 ou maior | Gravado como 0 |
| `chain` | O gatilho só dispara se o seguinte também casa |
| `select`, `size`, `hit` | Zero: a comparação é pelo endereço, de qualquer tamanho |

O endereço comparado é o primeiro byte do acesso. Um depurador que vigia um objeto usa a faixa NAPOT ou o par encadeado.

## 4. Contagem, interrupção e exceção

`icount` desconta uma unidade a cada instrução retirada ou que termina em exceção, nos modos escolhidos, e quando chega a zero o disparo vale antes da instrução seguinte. A instrução que arma o gatilho não conta. `itrigger` e `etrigger` disparam antes da primeira instrução do tratador.

## 5. Modo M e `tcontrol`

Um gatilho com ação 0 não dispara no modo M enquanto `tcontrol.mte` vale 0. A tomada de um trap guarda `mte` em `mpte` e o zera, e o `MRET` o devolve, o que impede o tratador de se interromper. O reset deixa `mte` em 0, e o software o liga.

## 6. Reserva pelo depurador

Só o modo de depuração grava `dmode`. O modo M não muda `tdata1` nem `tdata2` de um gatilho com `dmode`, e uma ação 1 sem `dmode` vira 0.

## 7. Temporização

A comparação do PC parte de um registrador. A comparação do endereço de load e store usa o endereço já registrado, e por isso um acesso espera um ciclo em EX enquanto algum gatilho de load ou store vale no modo corrente. Sem gatilho de dado armado não há espera.

## 8. Verificação

| Alvo | O que confere |
| :--- | :--- |
| `tests/python/unittests/cores/sdtrig.py` | Ação de exceção (execução, load, store, faixa, NAPOT, `icount`) e ação de depuração (execução, store, `icount`, `etrigger`, `itrigger`, proteção por `dmode`) |
| `tests/priv/sdtrig.S` | Os disparos de modo M e U comparados com o Spike |
| `tests/priv/sdtrig_c.S` e o teste de 16 bits de `cores/sdtrig.py` | Pontos de parada em instruções de 16 bits, em 0 e em 2 mod 4, e de 32 bits partida, nas duas ações |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
