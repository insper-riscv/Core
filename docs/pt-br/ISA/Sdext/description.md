# Sdext: implementação no Core

Este documento descreve o modo de depuração do Core. A extensão é ligada pela constante `ISA_SDEXT` do `config_pkg` (padrão `false`) e exige `ISA_ZICSR`. Desligada, ela não gera lógica, as entradas de depuração são ignoradas e as saídas ficam em `0`.

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Especificação | *RISC-V Debug Specification* 1.0, capítulo "Sdext" |
| Requisitos | [instructions.md](instructions.md) |

## 2. Modelo de execução

Parado, o hart não busca instruções. O *Debug Module* entrega uma palavra de 32 bits por vez, e o núcleo a executa no pipeline como uma instrução de modo máquina. A retomada reinicia a busca em `dpc`. Não há ROM de depuração nem região de memória do *Debug Module*.

## 3. Interface com o Debug Module

Todas as portas são do topo `core` e estão no domínio de clock do núcleo.

| Porta | Direção | Comportamento |
| :--- | :--- | :--- |
| `i_dbg_haltreq` | entrada | De nível. Com o hart rodando, a próxima instrução que chega a EX é abortada e o hart para |
| `i_dbg_resumereq` | entrada | De nível. Com o hart parado e sem instrução em andamento, o hart retoma em `dpc` |
| `i_dbg_resethaltreq` | entrada | O hart para antes da primeira instrução depois do reset |
| `i_dbg_ackhavereset` | entrada | Limpa `o_dbg_havereset` |
| `o_dbg_halted` | saída | O hart está no modo de depuração |
| `o_dbg_running` | saída | O hart está rodando |
| `o_dbg_resumeack` | saída | Pulso de um ciclo na retomada; o *Debug Module* baixa `i_dbg_resumereq` ao vê-lo |
| `o_dbg_havereset` | saída | Sobe no reset e fica até o reconhecimento |
| `i_dbg_instr_valid`, `i_dbg_instr` | entrada | Instrução oferecida ao hart parado |
| `o_dbg_instr_ready` | saída | A transferência acontece no ciclo em que `valid` e `ready` valem `1` |
| `o_dbg_instr_done` | saída | Pulso quando a instrução aceita termina |
| `o_dbg_instr_err` | saída | Junto de `done`: a instrução terminou em exceção |
| `i_dbg_data` | entrada | Valor de `data0`, lido pelo CSR `0x7B4` |
| `o_dbg_data`, `o_dbg_data_we` | saída | Valor e pulso de escrita do CSR `0x7B4` |

O CSR `0x7B4` fica na faixa reservada ao modo de depuração e é o espelho de `data0` (`hartinfo.dataaccess` igual a 0, com `dataaddr` igual a `0x7B4` e dois registradores `dscratch`).

| Acesso | Instruções que o *Debug Module* entrega |
| :--- | :--- |
| Ler `xN` | `csrw 0x7B4, xN` |
| Escrever `xN` | `csrr xN, 0x7B4` |
| Ler ou escrever um CSR | Salva um registrador em `dscratch0`, faz a operação por ele e o restaura |
| Ler ou escrever a memória | Loads e stores com o endereço num registrador |

## 4. Instruções no modo de depuração

| Instrução | Comportamento |
| :--- | :--- |
| `EBREAK` | Termina sem erro e sem entrar no pipeline; marca o fim de uma sequência |
| `DRET` | Termina sem entrar no pipeline e retoma o hart |
| Desvios, saltos, `AUIPC`, `MRET`, `MNRET` e codificações de 16 bits | Ilegais: terminam com erro |
| `ECALL` e qualquer exceção | Terminam com erro, sem alterar CSRs de trap |
| `WFI` | `NOP` |
| `FENCE.I` | Como no modo máquina, com o descarte da cache de dados e a invalidação da de instruções |

As instruções do modo de depuração não aparecem em `o_retire`, em `o_trap_take`, no registro RVFI nem na [RHTI](../../pipeline/RHTI.md), que informa só `trcstate` igual a `DEBUG`.

## 5. CSRs

| CSR | Endereço | Comportamento |
| :--- | :--- | :--- |
| `dcsr` | `0x7B0` | `debugver` 4; `ebreakm` (15), `ebreaku` (12, com `ISA_U`), `step` (2) e `prv` (1:0) graváveis; `cause` (8:6) e `nmip` (3) somente leitura; `mprven` (4) em 1; `stepie`, `stopcount` e `stoptime` em 0 |
| `dpc` | `0x7B1` | Bit 0 em zero e bit 1 gravável só com `ISA_ZCA` |
| `dscratch0`, `dscratch1` | `0x7B2`, `0x7B3` | Leitura e escrita |
| `data0` | `0x7B4` | Espelho do registrador do *Debug Module* |

## 6. Regras

1. A parada aborta a instrução em EX pelo mesmo caminho de uma interrupção: ela não tem efeito e é refeita na retomada. Um pedido de parada espera um `FENCE.I` ou uma instrução `Zcmp` terminar; o passo a passo e a parada no reset param antes de a instrução começar.
2. A entrada no modo de depuração não altera `mstatus`, `mepc`, `mcause` nem `mtval`. Com o modo U, o hart passa a M, `dcsr.prv` guarda o modo anterior e a retomada volta a `prv`, com `MPRV` zerado quando o destino é U.
3. Com `dcsr.step`, as interrupções ficam mascaradas até a instrução terminar.
4. `mcycle`, `time` e os contadores de eventos seguem no modo de depuração, e `minstret` conta as instruções entregues pelo *Debug Module*.

## 7. Verificação

| Alvo | O que confere |
| :--- | :--- |
| Testes por entidade | Controle do modo, banco de CSRs e filtro de instruções |
| Testes no núcleo | Parada em vários ciclos, inclusive durante multiplicação, divisão e espera externa, passo a passo, `EBREAK`, parada no reset, exceções no modo de depuração, interrupção retida e um programa no modo U |
| Provas formais | `formal/debug_ctrl_props.sv`, `formal/csr_debug_bank_props.sv` e `formal/debug_instr_filter_props.sv` |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
