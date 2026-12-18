# Modo usuário: implementação no Core

Este documento descreve o modo usuário do Core, sem modo supervisor. A extensão é ligada pela constante `ISA_U` do `config_pkg` (padrão `false`), exige `ISA_ZICSR` e, desligada, deixa o Core só com o modo máquina.

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Volume e seção | II, seções 3.1.6, 3.1.11, 3.1.18 e 3.3 |
| Fonte | Manual do RISC-V, arquitetura privilegiada, versão 20260120 |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Modo e transições

O banco `csr_umode_bank` guarda o modo corrente, que sai do reset em máquina.

| Evento | Novo modo | `mstatus` |
| :--- | :--- | :--- |
| Exceção ou interrupção | máquina | `MPP` recebe o modo anterior |
| `MRET` | `MPP` | `MPP` vira usuário e, ao sair do modo máquina, `MPRV` vira 0 |
| Interrupção não mascarável | máquina | sem mudança |
| `MNRET` | `mnstatus.MNPP` | ao sair do modo máquina, `MPRV` vira 0 |

`MPP` aceita só máquina (`11`) e usuário (`00`), e qualquer outro valor escrito vira usuário. No modo usuário as interrupções de máquina são tomadas sem olhar `mstatus.MIE`.

## 3. O que o modo usuário não pode

São instruções ilegais no modo usuário:

1. o acesso a um CSR cujo endereço pede um nível acima (bits 9 e 8 diferentes de `00`);
2. a leitura de um contador (`cycle`, `time`, `instret`, `hpmcounterN` e as metades altas) sem o bit dele em `mcounteren`;
3. `MRET` e `MNRET`;
4. `WFI` quando `mstatus.TW` vale 1.

O `ECALL` do modo usuário tem a causa 8 e o do modo máquina a causa 11.

## 4. CSRs

| CSR | Endereço | Comportamento |
| :--- | :--- | :--- |
| `mstatus` | `0x300` | Ganha `MPP`, `MPRV` e `TW` |
| `misa` | `0x301` | Ganha o bit `U` (bit 20), que vem de `ISA_U` |
| `mcounteren` | `0x306` | `CY`, `TM` e `IR` com `Zicntr`, `HPMn` dos contadores reais com `Zihpm` |
| `menvcfg`, `menvcfgh` | `0x30A`, `0x31A` | Lêem zero e ignoram a escrita, pois sem modo supervisor nenhum campo existe |

Com `Sscofpmf`, `mhpmeventNh` ganha o bit `UINH` (28), que inibe a contagem no modo usuário.

## 5. Verificação

O alvo `make test-priv` roda o mesmo programa no Spike e no Core e compara as observações de cada modo. A prova `formal/priv_props.sv` cobre o estado de privilégio e a negação de acesso.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
