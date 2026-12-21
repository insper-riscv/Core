# Core

🌐 [Português](README.md) · [English](README.en.md)

O Core é o processador do projeto [Insper RISC-V](https://github.com/insper-riscv), um núcleo RISC-V de 32 bits em VHDL-2008 com pipeline em ordem de cinco estágios. Cada extensão do conjunto de instruções (ISA) pode ser ligada ou desligada na síntese e na simulação.

Este repositório traz o núcleo e os seus testes. Memórias e periféricos são módulos separados. Quem os reúne numa plataforma completa é o [Insper-RISC-V](https://github.com/insper-riscv/Insper-RISC-V).

| Destino | Como o núcleo é usado hoje |
| :--- | :--- |
| Simulação | Testes deste repositório, com GHDL e cocotb |
| FPGA | Nas plataformas de placa do Insper-RISC-V |
| ASIC | No projeto sem biblioteca de processo do Insper-RISC-V |

## 1. O que o núcleo implementa

Uma **extensão** acrescenta instruções ou recursos à base da ISA. Um **CSR** é um registrador de controle e estado. Um **trap** é o desvio para um tratador, causado por uma exceção ou uma interrupção.

| Parte | O que existe |
| :--- | :--- |
| Base | RV32I, com 32 registradores, ou RV32E, com 16 |
| Multiplicação e divisão | M, ou Zmmul para ter só a multiplicação |
| CSRs e exceções | Zicsr, no modo máquina e, com U, no modo usuário |
| Contadores | Zicntr (ciclos, tempo e instruções), Zihpm (eventos) e Sscofpmf (estouro de contador) |
| Memória | Zicclsm (acesso desalinhado), Zifencei (`FENCE.I`), Zilsd e Zclsd (pares de load e store) |
| Condicionais e reservadas | Zicond e Zimop |
| Manipulação de bits | Zba, Zbb e Zbs (a extensão B), Zbc, Zbkb, Zbkc e Zbkx |
| Dicas | Zihintntl e Zihintpause |
| Instruções de 16 bits | Zca (a extensão C), Zcb, Zcmop e Zcmp |
| Recursos privilegiados | Interrupções de software, de timer e externa, falha de acesso a endereço fora do mapa, proteção de memória física (Smpmp e Smepmp), interrupção não mascarável (Smrnmi), modo de depuração (Sdext) e gatilhos de depuração (Sdtrig) |

## 2. Pipeline

Depois do reset, o núcleo busca a primeira instrução no endereço 0, na memória de boot. As memórias ficam fora do núcleo, ligadas às portas dele.

```mermaid
flowchart LR
    BOOT[(Memória de boot)] --> IF
    IMEM[(Memória de instruções)] --> IF
    IF["IF<br>busca"] --> ID["ID<br>decodifica"] --> EX["EX<br>executa"] --> MEM["MEM<br>acessa"] --> WB["WB<br>conclui"]
    MEM <--> DMEM[(Memória de dados)]
    MEM <--> EXT[(Barramento externo)]
    IMEM --> MEM
    EX -. desvio ou trap .-> IF
    MEM -. exceção de acesso .-> IF
    MEM -. adiantamento .-> EX
    WB -. adiantamento .-> EX
    WB -. escrita em registrador .-> ID
```

| Estágio | O que faz |
| :--- | :--- |
| IF | Escolhe o próximo endereço e busca a instrução |
| ID | Decodifica, lê os registradores e detecta dependências |
| EX | Opera a ULA, resolve desvios, multiplica, divide e trata CSRs |
| MEM | Lê ou escreve na memória de dados ou no barramento externo |
| WB | Ajusta o dado lido e escolhe o valor do registrador de destino |

| Situação | Comportamento |
| :--- | :--- |
| Resultado ainda no pipeline | É adiantado para EX |
| Uso do dado de um load | O pipeline espera até dois ciclos |
| Desvio ou salto tomado | É resolvido em EX, e as instruções do caminho errado são descartadas |
| Multiplicação, divisão, CSR ou memória lenta | O pipeline espera o resultado |

## 3. Configuração

A configuração tem duas partes. O pacote `config_pkg` diz **qual ISA** o software enxerga. Os generics da entidade `core` dizem **como** o núcleo é construído.

### 3.1. ISA

O `config_pkg` vem do [Common-Components](https://github.com/insper-riscv/Common-Components), em `src/common/`. Sem alteração, ele descreve um RV32I com Zicclsm.

Cada extensão tem uma constante `ISA_*`. A base E é `RVE` e os recursos privilegiados são `PRIV_*`. O mapa de memória e os caches também ficam ali.

As instruções de uma extensão desligada são ilegais. Sem Zicsr, o núcleo só sinaliza a exceção na saída `o_trap`.

| Para ligar | É preciso ligar |
| :--- | :--- |
| M | Zmmul |
| Zicntr, Zihpm, interrupções ou falhas de acesso | Zicsr |
| Sscofpmf | Zihpm e interrupções |
| Cache de instruções ou de dados | O acesso pelo barramento à memória correspondente |

Uma combinação que quebre essas regras interrompe a elaboração com uma mensagem.

Numa **plataforma** (núcleo, memórias e periféricos descritos num `platform.yaml`), o [`riscv-tools`](https://github.com/insper-riscv/Tools) gera o pacote a partir deste bloco.

```yaml
core:
  type: 32
  base: I
  extensions:
    - M
    - Zicclsm
    - Zicntr
```

Fora de uma plataforma, um script deste repositório escreve uma cópia do pacote com as constantes trocadas. Compile essa cópia no lugar do original.

```bash
bash formal/config_variant.sh --set "ISA_M=true ISA_ZMMUL=true" build/config_pkg.vhd
```

### 3.2. Generics

| Generic | Padrão | O que define |
| :--- | :--- | :--- |
| `time_external` | `false` | O CSR `time` copia o tempo recebido da plataforma em `i_mtime` |
| `tick_cycles` | `50` | Ciclos de relógio por incremento do contador interno de tempo |
| `hpm_counters` | `29` | Quantidade de contadores de eventos implementados |
| `hpm_width` | `64` | Largura em bits de cada contador de eventos |
| `early_fetch_addr` | `false` | Envia o endereço de busca um ciclo adiantado às memórias de instruções |
| `rvfi_trace` | `false` | Publica cada instrução concluída em `o_trace`, no formato RVFI (RISC-V Formal Interface) |
| `nmi_vector` | `4` | Endereço do tratador da interrupção não mascarável (Smrnmi), alinhado a 4 bytes |
| `nmi_exc_vector` | `8` | Endereço do tratador das exceções tomadas com `mnstatus.NMIE` em zero (Smrnmi), alinhado a 4 bytes |

## 4. Usar num projeto

Para ter um SoC pronto, com memórias, periféricos e placas, comece pelo [Insper-RISC-V](https://github.com/insper-riscv/Insper-RISC-V). Para usar só o núcleo no seu VHDL, siga os passos abaixo.

1. Adicione o Core ao seu repositório como submódulo. O submódulo dele, `src/common/`, precisa vir junto.

   ```bash
   git submodule add https://github.com/insper-riscv/Core.git
   git submodule update --init --recursive
   ```

2. Liste os arquivos VHDL em ordem de compilação.

   ```bash
   riscv-tools --root Core sources core
   ```

3. Se precisar de outra ISA, troque o `config_pkg` da lista pelo seu (seção 3.1).
4. Instancie a entidade `core`, do arquivo [`src/core/core.vhd`](src/core/core.vhd), e ligue as portas.

| Grupo de portas | O que liga |
| :--- | :--- |
| Relógio e reset | Um relógio e um reset ativo em nível alto |
| Instruções | Endereço de busca e palavras das memórias de boot e de instruções |
| Dados | Memória de dados, com escrita por byte |
| Barramento externo | Demais endereços, com sinais de espera e de erro |
| Cache | Busca, invalidação e descarga das caches externas |
| Interrupções e tempo | Linhas de software, de timer e externa, e o tempo da plataforma |
| Observação | Exceções, instruções concluídas e eventos para os contadores |

## 5. Testar

As ferramentas vêm prontas na imagem `ci-vhdl`, a mesma da integração contínua.

```bash
git clone --recurse-submodules https://github.com/insper-riscv/Core.git
cd Core
docker run --rm -it -v "$PWD:/workspace" -w /workspace ghcr.io/insper-riscv/ci-vhdl:latest bash
```

Dentro do contêiner, rode os alvos.

```bash
uv sync             # dependências Python dos testes
make check          # análise de todo o VHDL
make test           # testes cocotb
make test TEST=ALU  # um teste só
make profiles       # elaboração de várias combinações de extensões
make formal         # provas formais com SymbiYosys
make paths          # arquivos listados e forma do repositório
```

O alvo `make test-boot` roda o código de inicialização de cada extensão no simulador Spike. Ele usa a imagem `ci-elf`, que traz o compilador RISC-V.

## 6. Organização das pastas

| Pasta | Conteúdo |
| :--- | :--- |
| `src/core/` | A entidade de topo e os cinco estágios |
| `src/shared/` | Registradores do pipeline, banco de registradores, controle e adiantamento |
| `src/I-E/` | ULA e demais blocos das bases I e E |
| `src/M/`, `src/Zicsr/` e as outras com nome de extensão | O VHDL ou o código de inicialização daquela extensão |
| `src/trace/` | Registro das instruções concluídas |
| `src/common/` | Submódulo com os blocos genéricos e o `config_pkg` |
| `profiles/` | Combinações de base e extensões usadas na verificação |
| `formal/` | Propriedades e scripts das provas formais |
| `tests/` | Testes cocotb e testes do código de inicialização |
| `docs/` | Documentação em português e em inglês |

## 7. Por onde começar

| Quero | Leia |
| :--- | :--- |
| Entender o pipeline | [Arquitetura](docs/pt-br/pipeline/ARCHITECTURE.md) |
| Ligar memórias ao núcleo | [Contrato de barramento](docs/pt-br/contracts/02-barramento-e-memoria.md) |
| Criar uma extensão | [Contrato de extensão](docs/pt-br/contracts/01-contrato-de-extensao.md) |
| Contribuir | [CONTRIBUTING.md](CONTRIBUTING.md) |
| Ver todos os documentos | [Índice da documentação](docs/pt-br/README.md) |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](LICENSE).
