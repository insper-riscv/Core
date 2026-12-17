# `tests/python`: Testes Unitários por Entidade (Cocotb + GHDL)

🌐 [Português](README.md) · [English](README.en.md)

Suíte de testbenches em Python (cocotb) que exercita individualmente as entidades VHDL do processador e o topo `core`, conduzindo as portas diretamente a partir do simulador GHDL.

## 1. Estrutura de Diretórios

```text
tests/python/
├── runner.py                    # Carregador do catálogo e executor cocotb/GHDL
├── tests.json                   # Catálogo de alvos: nome -> {toplevel, sources, test_module, parameters}
├── unittests/
│   ├── common/                  # Entidades de src/shared/ e src/trace/ e tabela de referência (data/riscv_opcodes.csv)
│   ├── core/                    # Estágios do pipeline
│   ├── I/                       # Entidades das bases I e E
│   ├── M/                       # Decodificador, multiplicadores, divisor, fusão e unidade M
│   ├── Zicclsm/                 # misaligned_unit
│   ├── Zicntr/                  # tick_divider e csr_file com e sem Zicntr
│   ├── Zb*/                     # Zba, Zbb, Zbs, Zbkb, Zbc e Zbkx: decodificador e unidade de cada uma
│   ├── Zicond/                  # zicond_decode e zicond_unit
│   ├── Zicsr/                   # csr_decode, csr_file e trap_unit
│   ├── Zifencei/                # fencei_unit
│   ├── Zihintntl/               # zihintntl_decode
│   ├── Zihintpause/             # zihintpause_decode
│   ├── Zihpm/                   # hpm_counter_bank e csr_file com o Zihpm e o Sscofpmf
│   ├── Zimop/                   # zimop_decode
│   └── cores/                   # Testes de integração do topo core
├── utils/                       # Coleta do registro RVFI (rvfi.py)
└── sim_build/                   # Artefatos gerados por simulação (<grupo>/<nome>/waves.ghw)
```

## 2. Execução

```bash
make test                # Executa todas as entradas ativas de tests.json
make test TEST=ALU       # Executa apenas uma entrada específica pelo nome no catálogo
```

A variável de ambiente `SIM` seleciona o simulador (padrão `ghdl`).

## 3. Catálogo de Testes (`tests.json`)

Cada chave de `tests/python/tests.json` define um alvo de teste com os seguintes campos:

| Campo | Significado |
| :--- | :--- |
| `toplevel` | Nome da entidade VHDL sob teste (por exemplo, `alu`, `reg_file`, `core`) |
| `sources` | Lista de arquivos VHDL necessários, relativos à raiz do repositório e em ordem de dependência de compilação |
| `test_module` | Módulo Python contendo os testes `@cocotb.test()` |
| `parameters` | Dicionário opcional de generics passados ao simulador na elaboração (por exemplo, `{"tick_cycles": 4, "hpm_counters": 4}`); as extensões não são generics, e a entrada escolhe o `config_pkg` na lista `sources` (`build/configs/<variante>/config_pkg.vhd`, variantes de `formal/configs.yaml`) |
| `build_args` / `test_args` | Argumentos adicionais repassados ao GHDL (por exemplo, `["--std=08"]`) |
| `skip` | Booleano opcional; quando `true`, omite o alvo na execução completa sem filtro |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../LICENSE).
