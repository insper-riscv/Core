# Zicntr no Core

Este documento descreve como o Core implementa os contadores básicos `cycle`, `time` e `instret`, os CSRs de máquina `mcycle` e `minstret` que eles espelham, e o bloco contador de 64 bits que o Zihpm também usa. O que o manual exige está em [instructions.md](instructions.md), os contadores de desempenho estão em [Zihpm](../Zihpm/description.md), e o banco de CSRs que os hospeda (leitura, escrita atômica, ilegalidade) está em [Zicsr](../Zicsr/description.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 6, Zicntr and Zihpm Extensions for Counters, versão 2.0 (seção 6.1.1, Zicntr) |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Parâmetro | Onde é definido | Padrão | Efeito |
| :--- | :--- | :--- | :--- |
| `ISA_ZICNTR` | constante do `config_pkg` | `false` | Acrescenta o `time` e os espelhos somente leitura `cycle` e `instret`; exige `ISA_ZICSR` |
| `tick_cycles` | generic do `core` | 50 | Ciclos de clock por tick do `time` (50 dá 1 MHz a 50 MHz) |
| `time_external` | generic do `core` | `false` | O `time` espelha o `mtime` da porta `i_mtime` (o CLINT) no lugar do contador próprio |

A elaboração falha se `ISA_ZICNTR` for ligado sem `ISA_ZICSR`. O Zicntr independe do Zihpm.

## 3. Bloco contador de 64 bits

Todo contador é uma instância de `counter64`, que guarda o valor em duas metades. Com a largura padrão de 64 bits, cada metade tem 32 bits. O Zihpm instancia o mesmo bloco com uma largura $W$ de 1 a 64 bits, em que a metade baixa guarda os $\min(W,32)$ bits baixos e a metade alta os $W-32$ restantes (ausente quando $W \le 32$).

| Aspecto | Comportamento |
| :--- | :--- |
| Incremento | A metade baixa soma 1 nos ciclos com incremento habilitado |
| Vai-um | Quando a metade baixa estava em $2^{32}-1$, o vai-um fica registrado e a metade alta soma 1 no ciclo seguinte, sem somador de 64 bits no caminho combinacional |
| Leitura | A metade alta lida já inclui o vai-um pendente, então o par lido é sempre o valor ideal de 64 bits |
| Escrita na metade baixa | Substitui o valor e cancela o incremento e o vai-um do mesmo ciclo |
| Escrita na metade alta | Substitui o valor e descarta o vai-um pendente |
| Largura | Os bits de cada saída acima da largura da metade leem zero, e uma escrita guarda só os bits que cabem; o vai-um sai da metade baixa quando todos os seus bits valem um |
| Reset | Zera as duas metades e o vai-um |

Uma escrita vence o incremento do próprio ciclo, em cada metade.

## 4. Contadores do Zicntr

### 4.1. Endereços e regras

Há 3 contadores de 64 bits. O Core não implementa `mcounteren`, e o acesso a esse endereço é ilegal. O Core só tem o modo M, e o manual privilegiado diz que, em harts sem modo U, o `mcounteren` não deve existir ([seção 2.1.1.11](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html#mcounteren)).

| Contador | Metade baixa | Metade alta | Espelho somente leitura (baixa e alta) | Incrementa | Escrita |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `mcycle` | `0xB00` | `0xB80` | `cycle` em `0xC00` e `0xC80` | A cada ciclo de clock, inclusive nos ciclos de parada, salvo inibição | Sim, em cada metade |
| `minstret` | `0xB02` | `0xB82` | `instret` em `0xC02` e `0xC82` | A cada instrução retirada, um ciclo depois da retirada, salvo inibição ou cancelamento | Sim, em cada metade |
| `time` | `0xC01` | `0xC81` | Só existe a forma de leitura | A cada tick do divisor, sem inibição | Não |

Os endereços `0xB01` e `0xB81` não existem, e o `time` não tem forma de máquina. Escrever efetivamente em `cycle`, `instret` ou `time` é acesso ilegal (`mcause = 2`). Sem `ISA_ZICNTR` só `mcycle` e `minstret` existem.

### 4.2. Retirada de instruções

A instrução em EX é retirada quando é válida, o pipeline anda e não há exceção. O pulso de retirada fica pendente até o estágio MEM avançar (um ciclo, sem paradas), de modo que uma exceção de load ou store tomada em MEM o cancele, e o acesso que falha não conta em `minstret`.

| Situação | Efeito em `minstret` |
| :--- | :--- |
| Retirada pendente | A leitura de `minstret` e `instret` já soma a retirada pendente, e a soma efetiva ocorre quando o estágio MEM avança |
| Exceção de MEM com a retirada pendente | A retirada é cancelada e não conta |
| Escrita em `minstret` no mesmo ciclo | A retirada da própria instrução de escrita é descartada |
| Instrução que causa exceção em EX | Não gera pulso de retirada |

### 4.3. Divisor de tick e `time`

O `time` soma 1 a cada pulso do divisor de tick. O divisor conta de 0 a $tick\_cycles - 1$, emite o pulso no ciclo em que a contagem chega ao fim e volta a 0 no ciclo seguinte. O reset zera a contagem.

$$f_{time} = \frac{f_{clock}}{tick\_cycles}$$

Sem `time_external`, o `time` deriva do clock do próprio Core, e a resolução é fixada por `tick_cycles` (no mínimo 1). Com `time_external = true` (a plataforma tem CLINT) o `time` e o `timeh` são o sombreamento somente leitura do `mtime` de 64 bits que a plataforma entrega na porta `i_mtime`, como manda a seção 3.2.1 do volume privilegiado: o contador próprio e o divisor de tick não são instanciados, e o `time` segue uma escrita no `mtime` e o período do `mtime` do CLINT (`mtime_hz` do `platform.yaml`).

## 5. `mcountinhibit`

O registrador `mcountinhibit` fica em `0x320` e existe em todo perfil com `ISA_ZICSR`. Os bits da tabela abaixo aceitam escrita, os de contadores de eventos estão em [Zihpm](../Zihpm/description.md), e os demais leem zero e ignoram escrita.

| Bit | Inibe |
| :--- | :--- |
| 0 | `mcycle` |
| 1 | Nada (o `time` não é inibível) |
| 2 | `minstret` |

Um contador inibido mantém o valor e continua legível e gravável. A inibição de `minstret` também suspende a soma da retirada pendente que a leitura mostra.

## 6. Perfil sem `ISA_ZICNTR`

A especificação privilegiada exige `mcycle` e `minstret` no modo M, contando em 64 bits, com ou sem o Zicntr ([seção 2.1.1.10](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html#2-1-1-10-hardware-performance-monitor)). Sem a extensão, o que muda é a parte não privilegiada.

| CSR | Sem `ISA_ZICNTR` |
| :--- | :--- |
| `mcycle`, `minstret` e as metades altas | Contam e aceitam escrita |
| `mcountinhibit` | Bits 0 e 2 graváveis |
| `cycle`, `time`, `instret` e as metades altas | Inexistentes, e o acesso é ilegal (`mcause = 2`) |

## 7. Verificação formal

| Prova | Arquivo | O que garante |
| :--- | :--- | :--- |
| `counter64` | `formal/counter64_props.sv` do Common-Components | O par de metades é sempre o valor ideal de 64 bits, a escrita vence o incremento, o vai-um nunca se perde e o valor não decresce sem escrita (indução, cover) |
| `csr_file` com e sem Zicntr | `formal/csr_cntr_props.sv` | Contadores de eventos fixos em zero sem o Zihpm, espelhos ilegais sem o Zicntr, valores lidos de `mcycle`, `minstret` e espelhos, escrita por metade, espelhos e `time` somente leitura, bits 0 e 2 de `mcountinhibit` e cancelamento de retirada (BMC de 6 ciclos, cover) |

O procedimento das provas está em [FORMAL.md](../../formal/FORMAL.md).

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
