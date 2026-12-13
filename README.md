# Core

🌐 [Português](README.md) · [English](README.en.md)

Núcleo do processador RISC-V RV32 em VHDL-2008 organizado com uma pipeline de 5 estágios (IF, ID, EX, MEM e WB), modularizado por extensão da ISA (base `I` ou `E`, e as extensões `M`, `Zmmul`, `Zicsr`, `Zicntr`, `Zihpm`, `Zifencei`, `Zicclsm`, `Zicond`, `Zimop`, `Zihintntl`, `Zihintpause` e `Sscofpmf`) sob a entidade de topo (`core`), acompanhado de testes unitários por entidade via cocotb/GHDL e de verificação formal via SymbiYosys.

## 1. Documentação

- [AUTHORS.md](AUTHORS.md): autores com commits no repositório, com nome e conta do GitHub.
- [CONTRIBUTING.md](CONTRIBUTING.md): regras obrigatórias de contribuição, norma VHDL-2008 (`--std=08`), convenção de nomenclatura, prefixos `i_`/`o_`, cabeçalhos, docstrings e regras de documentação.
- [ISA/I/instructions.md](docs/pt-br/ISA/I/instructions.md): requisitos do manual do RISC-V para a base RV32I (estado do programador, formatos, as 37 instruções com codificação e semântica, `FENCE`, `ECALL`, `EBREAK`) e o comportamento do Core em cada caso.
- [ISA/I/description.md](docs/pt-br/ISA/I/description.md): implementação da base RV32I no Core, com estágios, decodificador de controle, ULA, extensores de imediato e de leitura, gerenciador de stores, adiantamento e hazards.
- [ISA/I/construcao-incremental.md](docs/pt-br/ISA/I/construcao-incremental.md): formatos das instruções de 32 bits do RISC-V e progressão incremental do caminho de dados para as 37 instruções da base RV32I.
- [ISA/I/ULA.md](docs/pt-br/ISA/I/ULA.md): código de operação, somador-subtrator compartilhado, desvios, deslocadores e seleção do resultado da ULA.
- [ARCHITECTURE.md](docs/pt-br/pipeline/ARCHITECTURE.md): microarquitetura do pipeline de 5 estágios, responsabilidades por estágio, caminhos de forwarding, detecção de hazard load-use, stall, flush e suporte às extensões `M`, `Zicsr` e `Zifencei`.
- [TRACE.md](docs/pt-br/pipeline/TRACE.md): registro de instruções retiradas no formato RVFI (porta `o_trace` e generic `dbg_trace`), o leiaute de cada campo, o arquivo do testbench, o mapa para o `--log-commits` do Spike e o que não bate com ele.
- [PIPELINE_ARCHITECTURE_GUIDE.md](docs/pt-br/pipeline/PIPELINE_ARCHITECTURE_GUIDE.md): referência detalhada dos sinais de interconexão entre os estágios, barreiras síncronas (`IF/ID`, `ID/EX`, `EX/MEM`, `MEM/WB`), equações de stall e flush e resolução de desvios.
- [ISA/I/DECODER.md](docs/pt-br/ISA/I/DECODER.md): tabela de decodificação da unidade de controle base, com os sinais de controle das 37 instruções da base RV32I e o comportamento de qualquer outra instrução como `NOP`.
- [contracts/01-contrato-de-extensao.md](docs/pt-br/contracts/01-contrato-de-extensao.md): contrato de diretórios por extensão, manifestos de perfil (`profiles/*.yaml`) e ponto único de integração de novas extensões na entidade de topo.
- [contracts/02-barramento-e-memoria.md](docs/pt-br/contracts/02-barramento-e-memoria.md): protocolo de barramento de instruções e de dados (mapa de memória por região, endereçamento em byte, habilitação por byte, handshake de espera por memória lenta, resposta de erro da porta externa e cache de instruções).
- [contracts/03-relogios-e-reset.md](docs/pt-br/contracts/03-relogios-e-reset.md): contrato K7, os papéis de relógio (`core`, `fetch`, `mem`, `mem_pin`, `rst`), a origem do valor de cada um e a latência do reset.
- [contracts/04-contrato-de-boot.md](docs/pt-br/contracts/04-contrato-de-boot.md): fragmentos de boot por extensão (`src/<Extensão>/boot.inc`), a ordem de inclusão, o estado que cada um deixa e a verificação em `tests/boot`.
- [ISA/Zicclsm/instructions.md](docs/pt-br/ISA/Zicclsm/instructions.md) e [ISA/Zicclsm/description.md](docs/pt-br/ISA/Zicclsm/description.md): o que a especificação de perfis exige da Zicclsm e a execução em hardware dos loads e stores desalinhados, classificação dos acessos, regiões cobertas em cada mapa de memória e o acesso em duas etapas que cruza a palavra.
- [FORMAL.md](docs/pt-br/formal/FORMAL.md): provas formais, engines de solver, arquivo de resultado por engine e a regra do agregador que decide o check `formal` do CI.
- [ISA/E/instructions.md](docs/pt-br/ISA/E/instructions.md): o que o manual exige da base RV32E, que só reduz os registradores inteiros a 16.
- [ISA/E/description.md](docs/pt-br/ISA/E/description.md): a constante `RVE` que escolhe o banco de 32 registradores (RV32I) ou de 16 (RV32E), a instrução ilegal com `x16` a `x31` e a ABI `ilp32e`.
- [ISA/Zicsr/instructions.md](docs/pt-br/ISA/Zicsr/instructions.md) e [ISA/Zicsr/description.md](docs/pt-br/ISA/Zicsr/description.md): extensão Zicsr, com as instruções, a codificação e as regras de leitura e escrita exigidas pelo manual, e a implementação no Core (banco de CSRs, exceções síncronas, `MRET`, redirecionamento e comportamento sem Zicsr).
- [ISA/Zicsr/boot.md](docs/pt-br/ISA/Zicsr/boot.md): o fragmento de boot do Zicsr, que deixa o estado de máquina sem interrupção habilitada nem pendente e com um tratador de trap seguro.
- [ISA/Zicntr/instructions.md](docs/pt-br/ISA/Zicntr/instructions.md) e [ISA/Zicntr/description.md](docs/pt-br/ISA/Zicntr/description.md): contadores básicos `cycle`, `time` e `instret` (Zicntr), com o que o manual exige, o bloco contador de 64 bits, a retirada de instruções, o divisor de tick e o `mcountinhibit`.
- [ISA/Zicntr/boot.md](docs/pt-br/ISA/Zicntr/boot.md): o fragmento de boot do Zicntr, que zera os contadores de máquina e os deixa contando.
- [ISA/Zihpm/instructions.md](docs/pt-br/ISA/Zihpm/instructions.md) e [ISA/Zihpm/description.md](docs/pt-br/ISA/Zihpm/description.md): contadores de desempenho `hpmcounter` (Zihpm), com o que o manual exige, a organização dos contadores de eventos, a regra de contagem e a tabela de eventos.
- [ISA/Zihpm/conformance.md](docs/pt-br/ISA/Zihpm/conformance.md): cada exigência do Zihpm confrontada com o comportamento do Core, com a evidência de cada linha.
- [ISA/Zihpm/boot.md](docs/pt-br/ISA/Zihpm/boot.md): o fragmento de boot do Zihpm, que deixa os 29 contadores de eventos sem evento escolhido e zerados.
- [ISA/Sscofpmf/description.md](docs/pt-br/ISA/Sscofpmf/description.md) e [ISA/Sscofpmf/conformance.md](docs/pt-br/ISA/Sscofpmf/conformance.md): a extensão Sscofpmf (estouro de contador e filtragem por modo) para o hart que só tem o modo máquina, e cada exigência confrontada com o comportamento do Core.
- [ISA/Sscofpmf/boot.md](docs/pt-br/ISA/Sscofpmf/boot.md): o fragmento de boot do Sscofpmf, que limpa o estado de estouro dos contadores de eventos.
- [profile/description.md](docs/pt-br/profile/description.md): os arquivos que definem os perfis, as regras que geram a matriz completa e os perfis de referência de `profiles/`.
- [timing/P1_EXCECAO_DE_ACESSO_EM_MEM.md](docs/pt-br/timing/P1_EXCECAO_DE_ACESSO_EM_MEM.md): a exceção de acesso decidida em MEM.
- [timing/P2_DADO_DE_LOAD_REGISTRADO.md](docs/pt-br/timing/P2_DADO_DE_LOAD_REGISTRADO.md): o dado de load registrado no fim de WB.
- [timing/P3_ULA_DESLOCADOR_E_MULTIPLEXADOR.md](docs/pt-br/timing/P3_ULA_DESLOCADOR_E_MULTIPLEXADOR.md): o deslocador e o multiplexador de resultado da ULA.
- [timing/P4_CLASSIFICACAO_DO_ENDERECO_REGISTRADA.md](docs/pt-br/timing/P4_CLASSIFICACAO_DO_ENDERECO_REGISTRADA.md): a classificação do endereço efetivo registrada no EX/MEM.
- [timing/P5_BUSCA_E_CACHE_DE_INSTRUCOES.md](docs/pt-br/timing/P5_BUSCA_E_CACHE_DE_INSTRUCOES.md): o laço da busca e a cache de instruções.
- [timing/P6_LEITURA_REGISTRADA_DO_ZIHPM.md](docs/pt-br/timing/P6_LEITURA_REGISTRADA_DO_ZIHPM.md): a leitura registrada do banco do Zihpm.
- [timing/STALL_REGISTRADO_DO_MULTDIV.md](docs/pt-br/timing/STALL_REGISTRADO_DO_MULTDIV.md): a parada do multiplicador e do divisor vinda de um flip-flop, e o efeito no caminho crítico.
- [timing/P7_FLUSH_SO_NOS_BITS_DE_CONTROLE.md](docs/pt-br/timing/P7_FLUSH_SO_NOS_BITS_DE_CONTROLE.md): os registradores de barreira limpam só os bits de controle no descarte.
- [timing/P8_ADIANTAMENTO_RESOLVIDO_EM_ID.md](docs/pt-br/timing/P8_ADIANTAMENTO_RESOLVIDO_EM_ID.md): a seleção do adiantamento resolvida em ID, registrada e replicada.
- [timing/P9_SEGUNDO_PATAMAR_DO_PERFIL_COMPLETO.md](docs/pt-br/timing/P9_SEGUNDO_PATAMAR_DO_PERFIL_COMPLETO.md): o cruzamento de palavra registrado, a escrita de `mepc`, `mcause` e `mtval` um ciclo depois do trap e a leitura do Zihpm em dois estágios.
- [timing/P10_EXCECAO_DE_ENDERECO_E_PALAVRA_SEGUINTE_REGISTRADAS.md](docs/pt-br/timing/P10_EXCECAO_DE_ENDERECO_E_PALAVRA_SEGUINTE_REGISTRADAS.md): a exceção de endereço de MEM decidida por bits registrados no EX/MEM e a palavra seguinte do acesso desalinhado registrada.
- [timing/P10_ESCRITA_TARDIA_DOS_CONTADORES.md](docs/pt-br/timing/P10_ESCRITA_TARDIA_DOS_CONTADORES.md): a escrita dos contadores de CSR com porta tardia própria, fora do decodificador geral.
- [timing/P11_CLASSIFICACAO_DO_BARRAMENTO_REGISTRADA_E_ENDERECO_DO_SOMADOR.md](docs/pt-br/timing/P11_CLASSIFICACAO_DO_BARRAMENTO_REGISTRADA_E_ENDERECO_DO_SOMADOR.md): a classificação do acesso como memória do barramento registrada no EX/MEM e o endereço efetivo tomado direto do somador da ULA.
- [timing/P12_DECISAO_TARDIA_DO_PC_E_CONTROLES_DECODIFICADOS_EM_REGISTRADOR.md](docs/pt-br/timing/P12_DECISAO_TARDIA_DO_PC_E_CONTROLES_DECODIFICADOS_EM_REGISTRADOR.md): a decisão de desvio entrando só no seletor final do PC, o deslocamento do MEM/WB decodificado em registrador, o load registrado da detecção de dependência e a exceção sem desvio para as escritas de CSR.
- [timing/P13_DESVIO_REGISTRADO_COMPARADOR_PROPRIO_E_LEITURA_REGISTRADA_DE_CSR.md](docs/pt-br/timing/P13_DESVIO_REGISTRADO_COMPARADOR_PROPRIO_E_LEITURA_REGISTRADA_DE_CSR.md): o desvio aplicado de um registrador, o comparador de desvio próprio, a leitura registrada de qualquer CSR e o resultado da ULA no último seletor.
- [ISA/M/instructions.md](docs/pt-br/ISA/M/instructions.md): instruções da extensão `M` conforme o manual do RISC-V (capítulo 11), com codificação, divisão, divisão por zero e estouro.
- [ISA/M/description.md](docs/pt-br/ISA/M/description.md): como o Core executa a `M`, com o decodificador, o divisor não-restaurador, a parada do pipeline, a fusão de pares e a verificação formal.
- [ISA/Zmmul/instructions.md](docs/pt-br/ISA/Zmmul/instructions.md): instruções da extensão `Zmmul` (só multiplicação, seção 11.1.3 do manual), com codificação e semântica.
- [ISA/Zmmul/description.md](docs/pt-br/ISA/Zmmul/description.md): como o Core executa a `Zmmul`, com a configuração, a decodificação sem divisão e o multiplicador (blocos DSP por padrão, Booth radix-2 como alternativa).
- [ISA/Zicond/instructions.md](docs/pt-br/ISA/Zicond/instructions.md) e [ISA/Zicond/description.md](docs/pt-br/ISA/Zicond/description.md): extensão Zicond (`czero.eqz` e `czero.nez`, capítulo 10 do manual), codificação, semântica e a execução no Core.
- [ISA/Zifencei/instructions.md](docs/pt-br/ISA/Zifencei/instructions.md) e [ISA/Zifencei/description.md](docs/pt-br/ISA/Zifencei/description.md): extensão Zifencei (`FENCE.I`), exigências do manual, regiões que passam pela cache de instruções, execução com e sem cache de dados write-back, efeito no pipeline e nas caches e custo. O fragmento de boot está em [ISA/Zifencei/boot.md](docs/pt-br/ISA/Zifencei/boot.md).
- [ISA/Zimop/instructions.md](docs/pt-br/ISA/Zimop/instructions.md) e [ISA/Zimop/description.md](docs/pt-br/ISA/Zimop/description.md): extensão Zimop (`mop.r.n` e `mop.rr.n`), exigências do manual, codificação das 40 instruções, decodificação no estágio ID e verificação.
- [ISA/Zihintntl/instructions.md](docs/pt-br/ISA/Zihintntl/instructions.md) e [ISA/Zihintntl/description.md](docs/pt-br/ISA/Zihintntl/description.md): extensão Zihintntl (`ntl.p1`, `ntl.pall`, `ntl.s1` e `ntl.all`), codificação das dicas e execução como `nop`.
- [ISA/Zihintpause/instructions.md](docs/pt-br/ISA/Zihintpause/instructions.md) e [ISA/Zihintpause/description.md](docs/pt-br/ISA/Zihintpause/description.md): extensão Zihintpause (`pause`), codificação da dica e execução como `nop`.
- [MEMORY_WIDTH.md](docs/pt-br/pipeline/MEMORY_WIDTH.md): regras do adaptador entre a palavra de 32 bits do Core e uma memória mais estreita ou mais larga, com endereço, máscara de bytes, leitura, sinal de pronto e interação com o acesso desalinhado.
- [bugs/DIVISOR_SEM_SINAL_ACIMA_DE_2_31.md](docs/pt-br/bugs/DIVISOR_SEM_SINAL_ACIMA_DE_2_31.md): análise matemática da faixa do resto parcial na divisão não-restauradora e do uso de 34 bits internos para divisores sem sinal acima de $2^{31}$.
- [bugs/FLUSH_COM_PIPELINE_PARADO.md](docs/pt-br/bugs/FLUSH_COM_PIPELINE_PARADO.md): análise da interação entre redirecionamento de desvio em EX e parada global do pipeline por espera de memória em MEM.
- [bugs/LOAD_EM_WB_DURANTE_STALL.md](docs/pt-br/bugs/LOAD_EM_WB_DURANTE_STALL.md): análise do load segurado em WB que era sobrescrito pelo load seguinte enquanto a unidade M para o pipeline.

## 2. Estrutura do Repositório

| Caminho | Conteúdo |
| :--- | :--- |
| `src/common/` | Submódulo [Common-Components](https://github.com/insper-riscv/Common-Components): os pacotes `config_pkg` e `utils_pkg` e os blocos genéricos (somador, flip-flop, registradores, contador de 64 bits, multiplexadores e decodificador one-hot) que o Core importa |
| `src/shared/` | Peças do Core usadas por todos os perfis: pacotes de tipos e constantes, registradores de barreira entre estágios, unidade de controle base, banco de registradores, unidades de forwarding e hazard e gerador de PC |
| `src/I-E/` | Blocos comuns às bases RV32I e RV32E (a RV32E só reduz o banco a 16 registradores), compostos pela ULA, extensor de imediatos, extensor de leitura de memória e gerenciador de alinhamento de stores |
| `src/M/` | Extensão de multiplicação e divisão inteira RV32M, contendo decodificador dedicado, multiplicador em blocos DSP (padrão) ou sequencial de Booth radix-2, divisor não-restaurador de 34 bits, registro de fusão de pares e unidade integradora |
| `src/Zicsr/` | Extensão de registradores de controle e estado (CSRs) do modo máquina e unidade de detecção de exceções síncronas e retorno de trap (`MRET`) |
| `src/Zihpm/` | Extensão dos contadores de eventos `hpmcounter3` a `hpmcounter31`, com o banco de contadores e a tabela de eventos do núcleo |
| `src/Zicntr/` | Extensão de contadores: `mcycle`, `minstret`, `time` e os espelhos `cycle`, `instret`, `time`, com o contador de 64 bits e o divisor do tempo |
| `src/Zicclsm/` | Unidade de acesso desalinhado à memória principal (`misaligned_unit`), que divide em duas etapas o acesso que cruza a palavra |
| `src/Zifencei/` | Extensão de sincronização da memória de instruções (`FENCE.I`), com suporte opcional a handshake de flush de cache de dados write-back |
| `src/Zicond/` | Extensão de condicionais zero (`czero.eqz` e `czero.nez`), com decodificador no estágio ID e unidade de execução no estágio EX |
| `src/Zimop/` | Extensão de operações possivelmente definidas (`mop.r.n` e `mop.rr.n`), que escrevem zero em `rd` |
| `src/Zihintntl/` | Extensão de dicas de localidade não temporal (`ntl.p1`, `ntl.pall`, `ntl.s1` e `ntl.all`), que executam como `nop` |
| `src/Zihintpause/` | Extensão da dica `pause`, que executa como `nop` |
| `src/Sscofpmf/` | Fragmento de boot da extensão Sscofpmf (estouro de contador de eventos); a lógica fica no `csr_file` e no banco de contadores do Zihpm, e exige Zihpm e as interrupções de máquina |
| `src/core/` | Entidades dos 5 estágios do pipeline (`stage_if`, `stage_id`, `stage_ex`, `stage_mem`, `stage_wb`) e topo estrutural do processador (`core`) |
| `src/trace/` | Pacote `trace_pkg` com o tipo `trace_t` do registro de instruções retiradas (RVFI), na porta `o_trace` do `core`, a entidade `trace_pipe`, que leva os dados das instruções até WB, e a `trace_retire`, que monta o registro ([documentação](docs/pt-br/pipeline/TRACE.md)) |
| `profiles/` | A especificação dos perfis (`matrix.yaml`) e os manifestos de fontes dos perfis que provam a compilação sem os diretórios opcionais (`rv32i.yaml`, `rv32i_zmmul.yaml`, `rv32im.yaml`, `rv32im_zicsr.yaml`, `rv32im_zicsr_irq.yaml`, `rv32im_zicond.yaml`, `rv32im_zimop.yaml`, `rv32im_zicsr_zifencei.yaml`, `rv32im_zicclsm_zicntr_zifencei.yaml`, `rv32im_zicclsm_zicntr_zihpm_zifencei.yaml`, `rv32im_zicclsm_zicntr_zihpm_zifencei_reduced.yaml`) em ordem de dependência |
| `formal/` | Propriedades em SystemVerilog (`*_props.sv`), as variantes do `config_pkg` (`configs.yaml`), o script de verificação formal via GHDL + Yosys + SymbiYosys (`run.py`) e o agregador dos engines (`aggregate.py`) ([documentação](docs/pt-br/formal/FORMAL.md)) |
| `tests/python/` | Testes unitários por entidade e de integração do topo em cocotb/GHDL ([documentação](tests/python/README.md)) |
| `tests/boot/` | Verificação dos fragmentos de boot: montagem de todas as combinações de macros e execução no Spike ([contrato](docs/pt-br/contracts/04-contrato-de-boot.md)) |

## 3. Perfis da ISA

O topo estrutural `core` lê uma constante booleana por extensão do `config_pkg` (Common-Components), que habilita ou desabilita a extensão em tempo de elaboração. O topo de uma plataforma compila o `config_pkg` gerado do `platform.yaml` no lugar do pacote padrão (RV32I com Zicclsm), e os testes e as provas formais trocam o arquivo por uma variante de `formal/configs.yaml`:

| Extensão | Constante | Padrão | Com a constante falsa |
| :--- | :--- | :--- | :--- |
| M | `ISA_M` | `false` | As instruções M são ilegais (causa 2 com Zicsr, `o_trap` sem Zicsr) |
| Zmmul | `ISA_ZMMUL` | `false` | As instruções de multiplicação são ilegais (causa 2 com Zicsr, `o_trap` sem Zicsr) |
| Zicsr | `ISA_ZICSR` | `false` | Sem CSRs nem traps; o core sinaliza a exceção em `o_trap` |
| Zicntr | `ISA_ZICNTR` | `false` | Sem os contadores `cycle`, `time` e `instret`; exige Zicsr |
| Zihpm | `ISA_ZIHPM` | `false` | Sem os contadores de eventos `hpmcounter3` a `hpmcounter31`; exige Zicsr, e `hpm_counters` e `hpm_width` dimensionam o banco |
| Zifencei | `ISA_ZIFENCEI` | `false` | `FENCE.I` é ilegal (causa 2 com Zicsr, `o_trap` sem Zicsr) |
| Zimop | `ISA_ZIMOP` | `false` | As 40 codificações de `mop.r.n` e `mop.rr.n` são ilegais (causa 2 com Zicsr, `o_trap` sem Zicsr) |
| Zihintntl | `ISA_ZIHINTNTL` | `false` | As quatro dicas `ntl.*` seguem como `ADD` em `x0`, que também é um `nop` |
| Zihintpause | `ISA_ZIHINTPAUSE` | `false` | `pause` segue como `FENCE`, que também é um `nop` |
| Zicclsm | `ISA_ZICCLSM` | `true` | Todo acesso desalinhado gera trap |
| Zicond | `ISA_ZICOND` | `false` | `czero.eqz` e `czero.nez` são ilegais (causa 2 com Zicsr, `o_trap` sem Zicsr) |
| Sscofpmf | `ISA_SSCOFPMF` | `false` | Sem estouro de contador; exige Zihpm e as interrupções de máquina |
| Interrupções de máquina | `PRIV_M_INTERRUPTS` | `false` | `mip` e `mie` ficam inertes e o `mtvec` não tem o modo vetorado; exige Zicsr |
| Falhas de acesso | `PRIV_ACCESS_FAULTS` | `false` | Sem falhas de acesso (causas 1, 5 e 7) fora do mapa válido; exige Zicsr |

As constantes do sistema de memória e da base também vêm do `config_pkg`, e os generics do `core` definem como ele é construído:

| Nome | Padrão | Significado |
| :--- | :--- | :--- |
| `RVE` | `false` | Base RV32E (16 registradores) quando verdadeiro, RV32I (32) quando falso |
| `MEM_L1I` | `false` | Existe cache de instruções; exige `FLASH_ON_BUS` |
| `FLASH_ON_BUS` | `false` | A FLASH é alcançada pelo barramento quando verdadeiro, pela porta direta do núcleo quando falso |
| `RAM_ON_BUS` | `false` | A RAM é alcançada pelo barramento quando verdadeiro, pela porta direta do núcleo quando falso |
| `MEM_L1D` | `false` | Existe cache de dados; exige `RAM_ON_BUS` |
| `time_external` | `false` | O CSR `time` espelha a porta `i_mtime` da plataforma (CLINT) no lugar do contador próprio |
| `tick_cycles` | `50` | Ciclos de clock do núcleo por tick do contador `time` |
| `hpm_counters` | `29` | Quantidade de contadores de eventos reais do Zihpm, e os outros leem zero |
| `hpm_width` | `64` | Largura em bits de cada contador de eventos real, de 0 a 64 |
| `early_addr` | `false` | As memórias de instrução leem o endereço um ciclo adiantado (`o_if_addr_nx`) |
| `dbg_trace` | `false` | Liga o registro de instruções retiradas na porta `o_trace` ([TRACE.md](docs/pt-br/pipeline/TRACE.md)) |

Um perfil é uma combinação dessas extensões, e duas regras definem as combinações válidas: o nome de um perfil nunca traz M e Zmmul juntas, porque M já inclui a multiplicação da Zmmul e liga a constante `ISA_ZMMUL`, e Zicntr e Zihpm implicam Zicsr, porque os contadores são CSRs. Um core sem Zicsr e sem Zicclsm também é válido: o acesso desalinhado só é sinalizado em `o_trap`. A base é o RV32I (`RVE` falso) ou o RV32E (`RVE` verdadeiro, ver [ISA/E/description.md](docs/pt-br/ISA/E/description.md)), e cada base aceita todas as 240 combinações de extensões, o que dá 480 perfis. A lista de perfis vem de `profiles/matrix.yaml`, que expande a Zimop e a Zicond como as demais e deixa de fora a Zihintntl, a Zihintpause, a Sscofpmf, as interrupções de máquina e as falhas de acesso; os perfis de referência `rv32im_zicond` e `rv32im_zimop` ligam cada uma sozinha na compilação do GHDL:

```bash
riscv-tools profiles --spec profiles/matrix.yaml                    # um nome por linha
riscv-tools profiles --spec profiles/matrix.yaml --format generics  # nome e constantes (-gisa_x=valor e -grve=valor, que o Makefile traduz em ISA_X e RVE)
make profile-matrix                                                        # elabora cada perfil com o seu config_pkg
```

Quando uma extensão está desabilitada pela sua constante, as instruções correspondentes são ilegais: com Zicsr geram a causa 2 do `mcause`, e sem Zicsr geram um pulso em `o_trap`, e em qualquer dos dois casos não escrevem registrador nem acessam a memória.

## 4. Verificação e Execução

### 4.1. Execução local

```bash
git clone --recurse-submodules https://github.com/insper-riscv/Core.git
cd Core
uv sync

make check          # Verificação de sintaxe VHDL de todos os fontes em ordem topológica
make profiles       # Compilação e elaboração independente de cada perfil em profiles/*.yaml
make test           # Execução da suíte completa de testes cocotb (ou make test TEST=ALU para um alvo)
make paths          # Validação de existência de todos os caminhos listados nos manifestos
make configs        # Geração do config_pkg de cada variante de formal/configs.yaml em build/configs/
make check-rv64     # Análise dos fontes com o config_pkg RV64
make test-boot      # Montagem dos fragmentos de boot e execução no Spike (exige a imagem ci-elf)
make formal         # Execução das provas formais (SymbiYosys) com o engine de FORMAL_ENGINE (bitwuzla por padrão)
```

Os alvos `check`, `check-rv64`, `profiles` e `paths` chamam o `riscv-tools`, que o `uv sync` não instala. Ele vem na imagem da seção 4.2 e é publicado pelo repositório [insper-riscv/Tools](https://github.com/insper-riscv/Tools).

### 4.2. Execução via Docker

A imagem `ghcr.io/insper-riscv/ci-vhdl:latest` publicada pelo repositório [insper-riscv/Infra](https://github.com/insper-riscv/Infra) já traz o GHDL (backend LLVM), Yosys, SymbiYosys, os solvers Yices e Bitwuzla, `uv`, Python 3.14 e cocotb 2.1.0 pré-instalados:

```bash
docker run --rm -v "$PWD:/workspace" -w /workspace ghcr.io/insper-riscv/ci-vhdl:latest \
  bash -c "uv sync && make check && make profiles && make test && make formal"
```

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](LICENSE).
