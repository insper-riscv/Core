# Core documentation

🌐 [Português](../pt-br/README.md) · [English](../en/README.md)

Index of all Core documents. For an overview, start with the [README](../../README.en.md).

## 1. Pipeline

| Subject | Document |
| :--- | :--- |
| Five-stage architecture | [ARCHITECTURE.md](pipeline/ARCHITECTURE.md) |
| Signals between stages | [PIPELINE_ARCHITECTURE_GUIDE.md](pipeline/PIPELINE_ARCHITECTURE_GUIDE.md) |
| Memory of another width | [MEMORY_WIDTH.md](pipeline/MEMORY_WIDTH.md) |
| Instruction record (RVFI) | [TRACE.md](pipeline/TRACE.md) |
| Signals for the trace encoder (RHTI) | [RHTI.md](pipeline/RHTI.md) |
| Trace encoder (E-Trace) | [ETRACE.md](pipeline/ETRACE.md) |
| Trace encoder (N-Trace) | [NTRACE.md](pipeline/NTRACE.md) |

## 2. Contracts

| Subject | Document |
| :--- | :--- |
| Creating an extension | [01-contrato-de-extensao.md](contracts/01-contrato-de-extensao.md) |
| Bus and memory | [02-barramento-e-memoria.md](contracts/02-barramento-e-memoria.md) |
| Clocks and reset | [03-relogios-e-reset.md](contracts/03-relogios-e-reset.md) |
| Startup | [04-contrato-de-boot.md](contracts/04-contrato-de-boot.md) |

## 3. Extensions

| Extension | Requirements | Implementation | Extras |
| :--- | :--- | :--- | :--- |
| I | [requirements](ISA/I/instructions.md) | [implementation](ISA/I/description.md) | [ALU](ISA/I/ULA.md), [decoder](ISA/I/DECODER.md), [step by step](ISA/I/construcao-incremental.md) |
| E | [requirements](ISA/E/instructions.md) | [implementation](ISA/E/description.md) |  |
| M | [requirements](ISA/M/instructions.md) | [implementation](ISA/M/description.md) |  |
| Zmmul | [requirements](ISA/Zmmul/instructions.md) | [implementation](ISA/Zmmul/description.md) |  |
| Zicsr | [requirements](ISA/Zicsr/instructions.md) | [implementation](ISA/Zicsr/description.md) | [boot](ISA/Zicsr/boot.md) |
| Zicntr | [requirements](ISA/Zicntr/instructions.md) | [implementation](ISA/Zicntr/description.md) | [boot](ISA/Zicntr/boot.md) |
| Zihpm | [requirements](ISA/Zihpm/instructions.md) | [implementation](ISA/Zihpm/description.md) | [boot](ISA/Zihpm/boot.md), [conformance](ISA/Zihpm/conformance.md) |
| Sscofpmf |  | [implementation](ISA/Sscofpmf/description.md) | [boot](ISA/Sscofpmf/boot.md), [conformance](ISA/Sscofpmf/conformance.md) |
| Zicclsm | [requirements](ISA/Zicclsm/instructions.md) | [implementation](ISA/Zicclsm/description.md) |  |
| Zifencei | [requirements](ISA/Zifencei/instructions.md) | [implementation](ISA/Zifencei/description.md) | [boot](ISA/Zifencei/boot.md) |
| Zicond | [requirements](ISA/Zicond/instructions.md) | [implementation](ISA/Zicond/description.md) |  |
| B | [requirements](ISA/B/instructions.md) | [implementation](ISA/B/description.md) |  |
| Zba | [requirements](ISA/Zba/instructions.md) | [implementation](ISA/Zba/description.md) |  |
| Zbb | [requirements](ISA/Zbb/instructions.md) | [implementation](ISA/Zbb/description.md) |  |
| Zbs | [requirements](ISA/Zbs/instructions.md) | [implementation](ISA/Zbs/description.md) |  |
| Zbc | [requirements](ISA/Zbc/instructions.md) | [implementation](ISA/Zbc/description.md) |  |
| Zbkb | [requirements](ISA/Zbkb/instructions.md) | [implementation](ISA/Zbkb/description.md) |  |
| Zbkc | [requirements](ISA/Zbkc/instructions.md) | [implementation](ISA/Zbkc/description.md) |  |
| Zbkx | [requirements](ISA/Zbkx/instructions.md) | [implementation](ISA/Zbkx/description.md) |  |
| Zimop | [requirements](ISA/Zimop/instructions.md) | [implementation](ISA/Zimop/description.md) |  |
| Zca | [requirements](ISA/Zca/instructions.md) | [implementation](ISA/Zca/description.md) |  |
| Zcb | [requirements](ISA/Zcb/instructions.md) | [implementation](ISA/Zcb/description.md) |  |
| Zcmop | [requirements](ISA/Zcmop/instructions.md) | [implementation](ISA/Zcmop/description.md) |  |
| Zcmp | [requirements](ISA/Zcmp/instructions.md) | [implementation](ISA/Zcmp/description.md) |  |
| Zcmt | [requirements](ISA/Zcmt/instructions.md) | [implementation](ISA/Zcmt/description.md) | [boot](ISA/Zcmt/boot.md) |
| Zce | [requirements](ISA/Zce/instructions.md) | [implementation](ISA/Zce/description.md) |  |
| Zilsd | [requirements](ISA/Zilsd/instructions.md) | [implementation](ISA/Zilsd/description.md) |  |
| Zclsd | [requirements](ISA/Zclsd/instructions.md) | [implementation](ISA/Zclsd/description.md) |  |
| Zihintntl | [requirements](ISA/Zihintntl/instructions.md) | [implementation](ISA/Zihintntl/description.md) |  |
| Zihintpause | [requirements](ISA/Zihintpause/instructions.md) | [implementation](ISA/Zihintpause/description.md) |  |
| U | [requirements](ISA/U/instructions.md) | [implementation](ISA/U/description.md) |  |
| Smpmp | [requirements](ISA/Smpmp/instructions.md) | [implementation](ISA/Smpmp/description.md) |  |
| Smepmp | [requirements](ISA/Smepmp/instructions.md) | [implementation](ISA/Smepmp/description.md) |  |
| Smrnmi | [requirements](ISA/Smrnmi/instructions.md) | [implementation](ISA/Smrnmi/description.md) |  |
| Sdext | [requirements](ISA/Sdext/instructions.md) | [implementation](ISA/Sdext/description.md) |  |
| Sdtrig | [requirements](ISA/Sdtrig/instructions.md) | [implementation](ISA/Sdtrig/description.md) |  |

## 4. Verification and profiles

| Subject | Document |
| :--- | :--- |
| Extension profiles | [description.md](profile/description.md) |
| Formal proofs | [FORMAL.md](formal/FORMAL.md) |
| Per-entity tests | [README.en.md](../../tests/python/README.en.md) |

## 5. Frequency and critical paths

| Subject | Document |
| :--- | :--- |
| Access exception decided in MEM | [P1](timing/P1_EXCECAO_DE_ACESSO_EM_MEM.md) |
| Registered load data | [P2](timing/P2_DADO_DE_LOAD_REGISTRADO.md) |
| ALU shifter and result selector | [P3](timing/P3_ULA_DESLOCADOR_E_MULTIPLEXADOR.md) |
| Registered address classification | [P4](timing/P4_CLASSIFICACAO_DO_ENDERECO_REGISTRADA.md) |
| Fetch and instruction cache | [P5](timing/P5_BUSCA_E_CACHE_DE_INSTRUCOES.md) |
| Registered Zihpm read | [P6](timing/P6_LEITURA_REGISTRADA_DO_ZIHPM.md) |
| Registered multiply and divide stall | [STALL](timing/STALL_REGISTRADO_DO_MULTDIV.md) |
| Flush of control bits only | [P7](timing/P7_FLUSH_SO_NOS_BITS_DE_CONTROLE.md) |
| Forwarding resolved in ID | [P8](timing/P8_ADIANTAMENTO_RESOLVIDO_EM_ID.md) |
| Second step of the full profile | [P9](timing/P9_SEGUNDO_PATAMAR_DO_PERFIL_COMPLETO.md) |
| Registered address exception and next word | [P10](timing/P10_EXCECAO_DE_ENDERECO_E_PALAVRA_SEGUINTE_REGISTRADAS.md) |
| Late counter writes | [P10](timing/P10_ESCRITA_TARDIA_DOS_CONTADORES.md) |
| Bus classification and adder address | [P11](timing/P11_CLASSIFICACAO_DO_BARRAMENTO_REGISTRADA_E_ENDERECO_DO_SOMADOR.md) |
| Late PC decision | [P12](timing/P12_DECISAO_TARDIA_DO_PC_E_CONTROLES_DECODIFICADOS_EM_REGISTRADOR.md) |
| Registered branch and CSR read | [P13](timing/P13_DESVIO_REGISTRADO_COMPARADOR_PROPRIO_E_LEITURA_REGISTRADA_DE_CSR.md) |
| Slow bit operations with one more cycle | [P14](timing/P14_BITS_OPERACAO_LENTA_COM_UM_CICLO_A_MAIS.md) |

## 6. Diagnosed defects

| Subject | Document |
| :--- | :--- |
| Unsigned divisor above 2^31 | [DIVISOR_SEM_SINAL_ACIMA_DE_2_31.md](bugs/DIVISOR_SEM_SINAL_ACIMA_DE_2_31.md) |
| Branch while the pipeline is stalled | [FLUSH_COM_PIPELINE_PARADO.md](bugs/FLUSH_COM_PIPELINE_PARADO.md) |
| Load overwritten during a stall | [LOAD_EM_WB_DURANTE_STALL.md](bugs/LOAD_EM_WB_DURANTE_STALL.md) |

## 7. Project

| Subject | Document |
| :--- | :--- |
| How to contribute | [CONTRIBUTING.en.md](../../CONTRIBUTING.en.md) |
| Authors | [AUTHORS.en.md](../../AUTHORS.en.md) |
| How to cite | [CITATION.cff](../../CITATION.cff) |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../LICENSE).
