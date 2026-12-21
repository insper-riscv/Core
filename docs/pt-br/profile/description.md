# Perfis do Core

Um perfil é uma combinação de extensões do RISC-V que o `core` implementa, escolhida pelas constantes do `config_pkg`. Este documento descreve os arquivos que definem os perfis, as regras que geram a matriz completa e os perfis de referência mantidos em `profiles/`.

## 1. Arquivos

| Arquivo | Conteúdo |
| :--- | :--- |
| `profiles/matrix.yaml` | As bases (RV32I e RV32E), as extensões com a constante do `config_pkg` que liga cada uma e as regras entre elas |
| `profiles/<perfil>.yaml` | Um perfil de referência, com `extensions`, `top`, `config` (as constantes do `config_pkg` que diferem do pacote padrão), `generics` (o que ainda é generic do `core`, `hpm_counters` e `hpm_width`) e a lista `sources` em ordem de dependência do GHDL |
| `paths.yaml` | Seção `provides` com as fontes de cada componente de `src/` e as dependências entre componentes |

## 2. Matriz

A matriz é a fonte única dos perfis válidos. O comando `riscv-tools profiles --spec profiles/matrix.yaml` a expande em 2 082 816 perfis, e o alvo `profile-matrix` do `Makefile`, que constrói uma amostra fixa de `MATRIX_SAMPLE` perfis (96 por padrão, por causa do limite de 15 minutos do job da CI), com cada base e cada extensão sozinha e combinações espalhadas pela matriz (`riscv-tools profiles --sample`), gera o `config_pkg` de cada um (`formal/build_profile.sh`, que troca o pacote padrão de `src/common` por uma variante de `formal/config_variant.sh`), analisa as fontes com ele e elabora o `core`, em paralelo.

### 2.1. Bases e extensões

| Item | Constante | Observação |
| :--- | :--- | :--- |
| RV32I | `RVE = false` | Base com 32 registradores |
| RV32E | `RVE = true` | Base com 16 registradores |
| Zicclsm | `ISA_ZICCLSM` | Acessos desalinhados tratados no hardware |
| Zicsr | `ISA_ZICSR` | Banco de CSRs e traps |
| Zicntr | `ISA_ZICNTR` | Implica Zicsr |
| Zihpm | `ISA_ZIHPM` | Implica Zicsr; parametrizado por `hpm_counters` e `hpm_width` |
| Zifencei | `ISA_ZIFENCEI` | Instrução `FENCE.I` |
| Zimop | `ISA_ZIMOP` | As 40 codificações `mop.r.n` e `mop.rr.n` |
| Zicond | `ISA_ZICOND` | `czero.eqz` e `czero.nez` |
| Zmmul | `ISA_ZMMUL` | Multiplicação sem divisão |
| B | `ISA_B` | Grupo de Zba, Zbb e Zbs; implica as três |
| Zba, Zbb, Zbs | `ISA_ZBA`, `ISA_ZBB`, `ISA_ZBS` | Manipulação de bits: endereços, básica e de um bit |
| Zbc, Zbkc | `ISA_ZBC`, `ISA_ZBKC` | Multiplicação sem transporte; Zbc implica Zbkc |
| Zbkb, Zbkx | `ISA_ZBKB`, `ISA_ZBKX` | Manipulação de bits e permutação para criptografia |
| Zca | `ISA_ZCA` | Instruções comprimidas de 16 bits |
| Zcb, Zcmp, Zcmop | `ISA_ZCB`, `ISA_ZCMP`, `ISA_ZCMOP` | Comprimidas de byte e meia palavra, empilhar e desempilhar, operações de propósito geral; implicam Zca |
| Zilsd, Zclsd | `ISA_ZILSD`, `ISA_ZCLSD` | Load e store de par de registradores, e a forma comprimida; Zclsd implica Zilsd e Zca |
| M | `ISA_M` | Multiplicação e divisão; implica Zmmul |
| Zcmt | `ISA_ZCMT` | Salto por tabela; implica Zca e Zicsr |
| Zce | `ISA_ZCE` | Grupo de Zca, Zcb, Zcmp e Zcmt; implica os quatro e Zicsr |

### 2.2. Regras entre extensões

| Regra | Efeito |
| :--- | :--- |
| M e Zmmul não aparecem juntas no nome | A M liga a Zmmul, e o nome do perfil traz só a M |
| Zicsr é exclusiva com Zicntr e com Zihpm | Os contadores são CSRs, então o nome do perfil com um deles não cita Zicsr |
| Zicntr e Zihpm podem coexistir | O nome traz `zicntr_zihpm` |

### 2.3. Nome do perfil

O nome começa pela base (`rv32i` ou `rv32e`), com `m` anexado direto quando M está ligada, e depois dos nomes das demais extensões em minúsculas, na ordem da lista `extensions` de `matrix.yaml`. Um perfil de teste fora dos nomes gerados leva o sufixo `_reduced`.

## 3. Perfis de referência

| Perfil | Extensões | Constantes e generics além dos de extensão |
| :--- | :--- | :--- |
| `rv32i` | I | `ISA_M = false`, `ISA_ZICCLSM = false` |
| `rv32i_zmmul` | I, Zmmul | `ISA_M = false`, `ISA_ZICCLSM = false` |
| `rv32im` | I, M | `ISA_ZICCLSM = false` |
| `rv32im_zicsr` | I, M, Zicsr | `ISA_ZICCLSM = false` |
| `rv32im_zicsr_irq` | I, M, Zicsr | `ISA_ZICCLSM = false`, `PRIV_M_INTERRUPTS = true` |
| `rv32im_zicsr_zifencei` | I, M, Zicsr, Zifencei | `ISA_ZICCLSM = false` |
| `rv32im_zicclsm_zicntr_zifencei` | I, M, Zicclsm, Zicntr, Zifencei | |
| `rv32im_zicclsm_zicntr_zihpm_zifencei` | I, M, Zicclsm, Zicntr, Zihpm, Zifencei | `hpm_counters => 29`, `hpm_width => 64` |
| `rv32im_zicclsm_zicntr_zihpm_zifencei_reduced` | as mesmas | `hpm_counters => 4`, `hpm_width => 40` |
| `rv32im_zimop` | I, M, Zimop | `ISA_ZICCLSM = false` |
| `rv32im_zicond` | I, M, Zicond | `ISA_ZICCLSM = false` |

Todos os perfis de referência têm `top: core` e analisam as mesmas unidades de extensão que o `core` instancia diretamente. As unidades desligadas pela constante saem da elaboração quando as instruções `generate` são avaliadas, então a lista `sources` não muda com a constante.

## 4. Componentes de `src/`

A seção `provides` de `paths.yaml` divide `src/` em componentes, um por pasta com fontes VHDL, mais o componente `constants`, que reúne os pacotes de constantes das pastas porque os decodificadores e as unidades de uma pasta leem as constantes das outras, e o componente `boot`, que reúne os fragmentos de assembly (`boot.inc`).

| Componente | Depende de |
| :--- | :--- |
| `constants`, `boot` | nenhum |
| `shared`, `I-E`, `M`, `Zicclsm`, `Zicntr`, `Zicond`, `Zifencei`, `Zimop`, `Zihintntl`, `Zihintpause`, `Zca`, `Zilsd`, `Zba`, `Zbb`, `Zbs`, `Zbkb`, `Zbc`, `Zbkx`, `Smrnmi`, `Smepmp`, `U`, `Sdext`, `Sdtrig`, `trace` | `constants` |
| `Zihpm` | `constants`, `Zicntr` |
| `Zcmp`, `Zcmt` | `constants`, `Zca` |
| `Smpmp` | `constants`, `Smepmp` |
| `Zicsr` | `constants`, `Zicntr`, `Zihpm`, `Zcmt`, `Sdext`, `Sdtrig`, `Smrnmi`, `U`, `Smpmp` |
| `core` | `constants`, `shared`, `I-E`, `M`, `Zicclsm`, `Zicond`, `Zicsr`, `Zifencei`, `Zimop`, `Zihintntl`, `Zihintpause`, `Zba`, `Zbb`, `Zbs`, `Zbkb`, `Zbc`, `Zbkx`, `trace`, `Zcmp`, `Zilsd` |

Cada componente declara em `requires` os blocos de `src/common/` (submódulo Common-Components) que usa, no formato `Common-Components/<componente>`, e `riscv-tools sources core` os resolve no manifesto do submódulo. A ordem das fontes dentro de cada componente é a ordem de dependência do GHDL, e o `check-paths` confere que cada arquivo listado existe.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
