# Smrnmi: implementação no Core

Este documento descreve a interrupção não mascarável retomável do Core. A extensão é ligada pela constante `ISA_SMRNMI` do `config_pkg` (padrão `false`) e exige `ISA_ZICSR`.

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Volume e seção | II, capítulo 8, "Smrnmi" Extension for Resumable Non-Maskable Interrupts, versão 1.0 |
| Fonte | Manual do RISC-V, arquitetura privilegiada, versão 20260120 |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Entrada e vetores

| Item | Valor |
| :--- | :--- |
| Entrada | `i_nmi` do topo `core`, de nível e no domínio de clock do núcleo |
| Vetor da NMI | generic `nmi_vector`, padrão `0x00000004` |
| Vetor das exceções com `NMIE` em 0 | generic `nmi_exc_vector`, padrão `0x00000008` |

O código no reset precisa, portanto, ter um salto em cada vetor, ou os generics precisam apontar para outro lugar.

## 3. CSRs

| CSR | Endereço | Comportamento |
| :--- | :--- | :--- |
| `mnscratch` | `0x740` | Livre para o tratador |
| `mnepc` | `0x741` | PC da instrução abortada, com o bit 0 em zero e o bit 1 gravável só com `ISA_ZCA` |
| `mncause` | `0x742` | Leitura e escrita; a NMI grava só o bit de interrupção (`0x80000000`) |
| `mnstatus` | `0x744` | `NMIE` (bit 3) e `MNPP` (bits 12 e 11) |

## 4. Regras

1. `NMIE` sai do reset em 0. Enquanto vale 0, a NMI e todas as interrupções estão mascaradas, e `MPRV` é ignorado.
2. O programa só consegue ligar `NMIE`. A tomada da NMI o desliga, e `MNRET` o liga de novo.
3. A NMI tem prioridade sobre exceções e interrupções, aborta a instrução em EX sem retirá-la e não altera `mstatus`, `mepc` nem `mcause`.
4. Uma exceção com `NMIE` em 0 atualiza `mepc`, `mcause`, `mtval` e `mstatus` como sempre e vai a `nmi_exc_vector`.
5. `MNRET` só existe no modo máquina e volta a `mnepc`, no modo de `MNPP`.

## 5. O que o software precisa fazer

O código de partida precisa instalar os dois vetores e depois ligar `mnstatus.NMIE` com `csrsi 0x744, 8`. Sem isso nenhuma interrupção é atendida.

## 6. Verificação

O alvo `make test-priv` compara os CSRs e o `MNRET` com o Spike e dirige a entrada `i_nmi` numa simulação própria, que o Spike não cobre. As provas `formal/rnmi_props.sv` e `formal/trap_priv_props.sv` cobrem o estado e a prioridade.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
