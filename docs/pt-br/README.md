# Documentação do Core

🌐 [Português](../pt-br/README.md) · [English](../en/README.md)

Índice de todos os documentos do Core. Para uma visão geral, comece pelo [README](../../README.md).

## 1. Pipeline

| Assunto | Documento |
| :--- | :--- |
| Arquitetura dos cinco estágios | [ARCHITECTURE.md](pipeline/ARCHITECTURE.md) |
| Sinais entre os estágios | [PIPELINE_ARCHITECTURE_GUIDE.md](pipeline/PIPELINE_ARCHITECTURE_GUIDE.md) |
| Memória de outra largura | [MEMORY_WIDTH.md](pipeline/MEMORY_WIDTH.md) |
| Registro de instruções (RVFI) | [TRACE.md](pipeline/TRACE.md) |
| Sinais para o codificador de trace (RHTI) | [RHTI.md](pipeline/RHTI.md) |
| Codificador de trace (E-Trace) | [ETRACE.md](pipeline/ETRACE.md) |
| Codificador de trace (N-Trace) | [NTRACE.md](pipeline/NTRACE.md) |

## 2. Contratos

| Assunto | Documento |
| :--- | :--- |
| Criar uma extensão | [01-contrato-de-extensao.md](contracts/01-contrato-de-extensao.md) |
| Barramento e memória | [02-barramento-e-memoria.md](contracts/02-barramento-e-memoria.md) |
| Relógios e reset | [03-relogios-e-reset.md](contracts/03-relogios-e-reset.md) |
| Inicialização | [04-contrato-de-boot.md](contracts/04-contrato-de-boot.md) |

## 3. Extensões

| Extensão | Requisitos | Implementação | Complementos |
| :--- | :--- | :--- | :--- |
| I | [requisitos](ISA/I/instructions.md) | [implementação](ISA/I/description.md) | [ULA](ISA/I/ULA.md), [decodificador](ISA/I/DECODER.md), [passo a passo](ISA/I/construcao-incremental.md) |
| E | [requisitos](ISA/E/instructions.md) | [implementação](ISA/E/description.md) |  |
| M | [requisitos](ISA/M/instructions.md) | [implementação](ISA/M/description.md) |  |
| Zmmul | [requisitos](ISA/Zmmul/instructions.md) | [implementação](ISA/Zmmul/description.md) |  |
| Zicsr | [requisitos](ISA/Zicsr/instructions.md) | [implementação](ISA/Zicsr/description.md) | [boot](ISA/Zicsr/boot.md) |
| Zicntr | [requisitos](ISA/Zicntr/instructions.md) | [implementação](ISA/Zicntr/description.md) | [boot](ISA/Zicntr/boot.md) |
| Zihpm | [requisitos](ISA/Zihpm/instructions.md) | [implementação](ISA/Zihpm/description.md) | [boot](ISA/Zihpm/boot.md), [conformidade](ISA/Zihpm/conformance.md) |
| Sscofpmf |  | [implementação](ISA/Sscofpmf/description.md) | [boot](ISA/Sscofpmf/boot.md), [conformidade](ISA/Sscofpmf/conformance.md) |
| Zicclsm | [requisitos](ISA/Zicclsm/instructions.md) | [implementação](ISA/Zicclsm/description.md) |  |
| Zifencei | [requisitos](ISA/Zifencei/instructions.md) | [implementação](ISA/Zifencei/description.md) | [boot](ISA/Zifencei/boot.md) |
| Zicond | [requisitos](ISA/Zicond/instructions.md) | [implementação](ISA/Zicond/description.md) |  |
| B | [requisitos](ISA/B/instructions.md) | [implementação](ISA/B/description.md) |  |
| Zba | [requisitos](ISA/Zba/instructions.md) | [implementação](ISA/Zba/description.md) |  |
| Zbb | [requisitos](ISA/Zbb/instructions.md) | [implementação](ISA/Zbb/description.md) |  |
| Zbs | [requisitos](ISA/Zbs/instructions.md) | [implementação](ISA/Zbs/description.md) |  |
| Zbc | [requisitos](ISA/Zbc/instructions.md) | [implementação](ISA/Zbc/description.md) |  |
| Zbkb | [requisitos](ISA/Zbkb/instructions.md) | [implementação](ISA/Zbkb/description.md) |  |
| Zbkc | [requisitos](ISA/Zbkc/instructions.md) | [implementação](ISA/Zbkc/description.md) |  |
| Zbkx | [requisitos](ISA/Zbkx/instructions.md) | [implementação](ISA/Zbkx/description.md) |  |
| Zimop | [requisitos](ISA/Zimop/instructions.md) | [implementação](ISA/Zimop/description.md) |  |
| Zca | [requisitos](ISA/Zca/instructions.md) | [implementação](ISA/Zca/description.md) |  |
| Zcb | [requisitos](ISA/Zcb/instructions.md) | [implementação](ISA/Zcb/description.md) |  |
| Zcmop | [requisitos](ISA/Zcmop/instructions.md) | [implementação](ISA/Zcmop/description.md) |  |
| Zcmp | [requisitos](ISA/Zcmp/instructions.md) | [implementação](ISA/Zcmp/description.md) |  |
| Zcmt | [requisitos](ISA/Zcmt/instructions.md) | [implementação](ISA/Zcmt/description.md) | [boot](ISA/Zcmt/boot.md) |
| Zce | [requisitos](ISA/Zce/instructions.md) | [implementação](ISA/Zce/description.md) |  |
| Zilsd | [requisitos](ISA/Zilsd/instructions.md) | [implementação](ISA/Zilsd/description.md) |  |
| Zclsd | [requisitos](ISA/Zclsd/instructions.md) | [implementação](ISA/Zclsd/description.md) |  |
| Zihintntl | [requisitos](ISA/Zihintntl/instructions.md) | [implementação](ISA/Zihintntl/description.md) |  |
| Zihintpause | [requisitos](ISA/Zihintpause/instructions.md) | [implementação](ISA/Zihintpause/description.md) |  |
| U | [requisitos](ISA/U/instructions.md) | [implementação](ISA/U/description.md) |  |
| Smpmp | [requisitos](ISA/Smpmp/instructions.md) | [implementação](ISA/Smpmp/description.md) |  |
| Smepmp | [requisitos](ISA/Smepmp/instructions.md) | [implementação](ISA/Smepmp/description.md) |  |
| Smrnmi | [requisitos](ISA/Smrnmi/instructions.md) | [implementação](ISA/Smrnmi/description.md) |  |
| Sdext | [requisitos](ISA/Sdext/instructions.md) | [implementação](ISA/Sdext/description.md) |  |
| Sdtrig | [requisitos](ISA/Sdtrig/instructions.md) | [implementação](ISA/Sdtrig/description.md) |  |

## 4. Verificação e perfis

| Assunto | Documento |
| :--- | :--- |
| Perfis de extensões | [description.md](profile/description.md) |
| Provas formais | [FORMAL.md](formal/FORMAL.md) |
| Testes por entidade | [README.md](../../tests/python/README.md) |

## 5. Frequência e caminhos críticos

| Assunto | Documento |
| :--- | :--- |
| Exceção de acesso decidida em MEM | [P1](timing/P1_EXCECAO_DE_ACESSO_EM_MEM.md) |
| Dado de load registrado | [P2](timing/P2_DADO_DE_LOAD_REGISTRADO.md) |
| Deslocador e seletor da ULA | [P3](timing/P3_ULA_DESLOCADOR_E_MULTIPLEXADOR.md) |
| Classificação do endereço registrada | [P4](timing/P4_CLASSIFICACAO_DO_ENDERECO_REGISTRADA.md) |
| Busca e cache de instruções | [P5](timing/P5_BUSCA_E_CACHE_DE_INSTRUCOES.md) |
| Leitura registrada do Zihpm | [P6](timing/P6_LEITURA_REGISTRADA_DO_ZIHPM.md) |
| Parada registrada do multiplicador e divisor | [STALL](timing/STALL_REGISTRADO_DO_MULTDIV.md) |
| Descarte só nos bits de controle | [P7](timing/P7_FLUSH_SO_NOS_BITS_DE_CONTROLE.md) |
| Adiantamento resolvido em ID | [P8](timing/P8_ADIANTAMENTO_RESOLVIDO_EM_ID.md) |
| Segundo patamar do perfil completo | [P9](timing/P9_SEGUNDO_PATAMAR_DO_PERFIL_COMPLETO.md) |
| Exceção de endereço e palavra seguinte registradas | [P10](timing/P10_EXCECAO_DE_ENDERECO_E_PALAVRA_SEGUINTE_REGISTRADAS.md) |
| Escrita tardia dos contadores | [P10](timing/P10_ESCRITA_TARDIA_DOS_CONTADORES.md) |
| Classificação do barramento e endereço do somador | [P11](timing/P11_CLASSIFICACAO_DO_BARRAMENTO_REGISTRADA_E_ENDERECO_DO_SOMADOR.md) |
| Decisão tardia do PC | [P12](timing/P12_DECISAO_TARDIA_DO_PC_E_CONTROLES_DECODIFICADOS_EM_REGISTRADOR.md) |
| Desvio e leitura de CSR registrados | [P13](timing/P13_DESVIO_REGISTRADO_COMPARADOR_PROPRIO_E_LEITURA_REGISTRADA_DE_CSR.md) |
| Operações lentas de bits com um ciclo a mais | [P14](timing/P14_BITS_OPERACAO_LENTA_COM_UM_CICLO_A_MAIS.md) |

## 6. Defeitos diagnosticados

| Assunto | Documento |
| :--- | :--- |
| Divisor sem sinal acima de 2^31 | [DIVISOR_SEM_SINAL_ACIMA_DE_2_31.md](bugs/DIVISOR_SEM_SINAL_ACIMA_DE_2_31.md) |
| Desvio com o pipeline parado | [FLUSH_COM_PIPELINE_PARADO.md](bugs/FLUSH_COM_PIPELINE_PARADO.md) |
| Load sobrescrito durante uma parada | [LOAD_EM_WB_DURANTE_STALL.md](bugs/LOAD_EM_WB_DURANTE_STALL.md) |

## 7. Projeto

| Assunto | Documento |
| :--- | :--- |
| Como contribuir | [CONTRIBUTING.md](../../CONTRIBUTING.md) |
| Autores | [AUTHORS.md](../../AUTHORS.md) |
| Como citar | [CITATION.cff](../../CITATION.cff) |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../LICENSE).
