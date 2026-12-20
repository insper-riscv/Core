# Extensão Zcmt: Implementação no Core

Este documento descreve como o Core executa `cm.jt` e `cm.jalt` e guarda o CSR `jvt`. O que o manual exige está em [instructions.md](instructions.md), e o fragmento de boot em [boot.md](boot.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 28, "Zc*" Extension for Code Size Reduction, `Zcmt` versão 1.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZCMT` | `false` | Instancia o sequenciador no estágio ID, o CSR `jvt` e a leitura da tabela na porta de instruções |

A `ISA_ZCMT` exige `ISA_ZCA` e `ISA_ZICSR`, e a elaboração falha sem elas. Com o padrão, nenhum dos três blocos existe e o núcleo é o mesmo de antes.

## 3. Estrutura

| Etapa | Entidade | Função |
| :--- | :--- | :--- |
| ID | `zcmt_sequencer` | Reconhece a instrução, pede a entrada da tabela e a troca por um `jalr` |
| IF | `stage_if` | Lê o endereço da entrada pela porta de instruções no lugar da busca |
| EX | `csr_jvt_bank` | Guarda `jvt`, dentro do banco de CSRs |
| EX | `stage_ex` | Gera a falha de busca da entrada |

## 4. Decodificação no Estágio ID

A tabela está na memória de instruções, que pode não ser legível pela porta de dados. Por isso a entrada é lida pela porta de instruções, com a instrução parada em ID, e só depois o salto entra no estágio EX.

| Ciclo | Passo | Ação |
| :--- | :--- | :--- |
| 0 | Endereço | Soma `jvt.base` e o índice vezes 4, e registra |
| 1 | Apresentação | O endereço vai à memória de instruções e é conferido como uma busca |
| 2 | Captura | A palavra lida é registrada; uma falha da cache prolonga este passo |
| 3 | Salto | O ID entrega `jalr rd, 0(x0)` com a palavra lida no lugar de `rs1` |

Durante os três primeiros ciclos o PC e o IF/ID ficam parados e o ID/EX recebe uma bolha. A sequência só começa sem instrução CSR mais antiga no estágio EX, porque ela pode estar escrevendo `jvt`, e um descarte do IF/ID a recomeça.

### 4.1. Instruções Desligadas

Sem `ISA_ZCMT`, a codificação é reservada no descompressor e gera instrução ilegal, e o endereço `0x017` é um CSR inexistente.

## 5. Execução no Estágio EX

O salto é um `jalr` comum: zera o bit 0 do alvo, grava `pc + 2` em `rd` (`ra` em `cm.jalt`, `x0` em `cm.jt`) e redireciona o PC como qualquer salto. A instrução retira uma vez, e o registro de trace traz a instrução de 16 bits, o alvo lido da tabela como próximo PC e `rs1` zero.

### 5.1. Exceções e Interrupções

| Situação | Comportamento |
| :--- | :--- |
| Entrada em região não executável, com `PRIV_ACCESS_FAULTS`, ou negada pela PMP | A memória não é lida; causa 1, `mepc` na instrução de salto, `mtval` no endereço da entrada e `ra` intacto |
| Entrada além de `ADDR_BITS`, sem `PRIV_ACCESS_FAULTS` | A entrada lida é zero, como numa busca de instrução |
| Interrupção durante a leitura | Fica pendente até o `jalr` chegar ao EX; `mepc` é o da instrução de salto, que roda de novo |

### 5.2. Conferência pela PMP

A busca da entrada é uma busca de instrução e precisa da mesma conferência: permissão de execução no modo de privilégio atual (sem o efeito de `MPRV`), sobre a palavra inteira do endereço `o_tbl_addr` do estágio ID, enquanto `o_tbl_fetch` pede a leitura. A negação entra em `i_tbl_denied` no mesmo ciclo, o sequenciador não lê a memória e o EX gera a causa 1. No `core`, com `PRIV_PMP_ENTRIES` maior que zero, uma instância de `pmp_check` confere `tbl_addr` e liga `tbl_denied`; sem PMP o sinal vale zero.

## 6. Parada do Pipeline

| Caso | Ciclos de parada em ID |
| :--- | :---: |
| Entrada respondida no mesmo ciclo | 3 |
| Falha da cache de instruções na entrada | 3 mais os da falha |
| Instrução CSR mais antiga em EX | mais 1 ou 2 |

O salto em si custa o mesmo de um `jalr`.

## 7. Software e Ligador

O Core só executa a instrução. Quem monta a tabela é o programa ou o ligador.

| Item | Requisito |
| :--- | :--- |
| Alinhamento | 64 bytes, o dos bits baixos de `jvt` |
| Tamanho | Até 256 palavras: `cm.jt` usa as 32 primeiras e `cm.jalt` as demais |
| Posição | Memória executável. Numa imagem do `picolibc`, uma seção `.text.jvt` cai na memória de instruções sem mudar o script do ligador |
| Símbolo | A psABI dá o nome `__jvt_base$` à base da tabela e `.riscv.jvt` à seção que o ligador cria na relaxação para salto por tabela |
| `jvt` | O programa o escreve antes do primeiro salto, com `la t0, __jvt_base$` e `csrw jvt, t0` |
| Tarefas | `jvt` é estado do contexto: um sistema operacional o salva e restaura quando as tarefas usam tabelas diferentes |

O `ld` do GNU Binutils 2.47 monta `cm.jt` e `cm.jalt` escritos no programa, mas não faz a relaxação que os gera a partir de chamadas comuns.

## 8. Verificação Formal

As propriedades de `formal/zcmt_sequencer_props.sv` verificam o sequenciador por BMC e cobertura, com três mutantes (ver [FORMAL.md](../../formal/FORMAL.md)). A porta só lê a entrada da tabela enquanto o estágio espera, nunca um endereço negado, o `jalr` traz o `rd` do índice e sai com a palavra que a memória respondeu, ou com o endereço da entrada na falha.

No núcleo, `tests/priv/zcmt.S` compara com o Spike o `jvt`, os saltos com e sem ligação, o acesso do modo U e a falha de busca da tabela.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
