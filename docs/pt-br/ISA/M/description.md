# Extensão M: Implementação no Core

Este documento descreve como o Core executa as instruções da `M`. O que o manual exige (codificação e semântica) está em [instructions.md](instructions.md). A multiplicação é compartilhada com a `Zmmul`, e os multiplicadores estão descritos em [Zmmul](../Zmmul/description.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 11, M Extension for Integer Multiplication and Division, versão 2.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

As constantes do `config_pkg` escolhem o que é instanciado.

| Constante | Padrão | Valores | Efeito |
| :--- | :--- | :--- | :--- |
| `ISA_M` | `false` | `true`, `false` | Instancia o decodificador, o multiplicador e o divisor (8 instruções) |
| `MUL_IMPL` | `FPGA_DSP` | `FPGA_DSP`, `ASIC_ITER`, `ASIC_TREE`, `ASIC_SYNTH` | Circuito do multiplicador |
| `MUL_RADIX` | 2 | 2, 4 | Base do recodificador Booth de `ASIC_ITER` e `ASIC_TREE` |
| `MUL_STAGES` | 2 | 1 a 4 | Estágios de pipeline de `ASIC_TREE` e `ASIC_SYNTH` |
| `DIV_RADIX` | 2 | 2, 4 | Base do divisor |

Um valor fora da faixa, `MUL_RADIX` 4 fora de `ASIC_ITER` e `ASIC_TREE`, ou `MUL_STAGES` diferente de 2 fora de `ASIC_TREE` e `ASIC_SYNTH` interrompem a elaboração.

O decodificador e a unidade de execução são gerados quando `ISA_ZMMUL` vale `true`, e o divisor só quando `ISA_M` vale `true`. Como a M contém a Zmmul, `ISA_M` exige `ISA_ZMMUL`, e a elaboração falha sem ela. O perfil sem divisão liga só `ISA_ZMMUL`, descrito em [Zmmul](../Zmmul/description.md). Os nomes de perfil nunca trazem as duas extensões juntas (ver o [README](../../../../README.md)).

## 3. Estrutura

| Etapa | Entidade | Função |
| :--- | :--- | :--- |
| ID | `m_decode` | Reconhece a instrução da extensão e ativa os controles |
| EX | `multdiv` | Estende os operandos, coordena a operação, escolhe o resultado e gera a parada do pipeline |
| EX | `dsp_multiplier_rv32` | Produto pelo operador `*`, para `FPGA_DSP` e `ASIC_SYNTH` |
| EX | `booth_multiplier_rv32` | Booth sequencial, para `ASIC_ITER` |
| EX | `tree_multiplier` | Árvore de Dadda, para `ASIC_TREE`, com `partial_products`, `dadda_level` e `dots_cut` |
| EX | `mul_pipe_ctrl` | Linha do tempo dos multiplicadores com pipeline |
| EX | `iterative_divider` | Quociente e resto (instruções de divisão) |
| EX | `muldiv_fusion` | Guarda a última operação para a fusão de pares |

## 4. Decodificação no Estágio ID

O decodificador reivindica a instrução quando o `opcode` é o de operações entre registradores, o `funct7` vale `0000001` e o `funct3` pertence às operações implementadas. Ao reivindicá-la, ativa três controles.

| Controle | Valor | Efeito |
| :--- | :--- | :--- |
| Seleção do resultado da unidade de multiplicação e divisão | `1` | O estágio EX usa o resultado da unidade em vez da ULA |
| Escrita em `rd` | `1` | O resultado é gravado no banco de registradores |
| Operando A | `rs1` | O primeiro operando vem de `rs1` |

O parâmetro de divisão do decodificador recebe o valor de `ISA_M`. Sem divisão (perfil `Zmmul`), só os `funct3` com o bit 2 em zero são reivindicados, ou seja, as quatro multiplicações.

### 4.1. Instruções Desligadas

Quando uma instrução com `funct7 = 0000001` não é reivindicada, seja porque nenhuma das extensões está ligada, seja porque o `funct3` é de divisão no perfil `Zmmul`, a unidade de controle a marca como ilegal. O estágio ID só anula essa marca para as instruções que o decodificador reivindicou. Sem as duas extensões, o estágio EX não instancia a unidade, e a parada e o resultado dela ficam fixos em zero.

## 5. Execução no Estágio EX

A `multdiv` gera um pulso de início no primeiro ciclo em que uma instrução da extensão válida entra no estágio EX, guarda o `funct3` desde esse pulso e aciona o multiplicador (bit 2 do `funct3` em zero) ou o divisor (bit 2 em um). Os operandos são os valores de `rs1` e `rs2` já com o adiantamento de dados aplicado.

O `funct3` diz quais operandos têm sinal.

| Instruções | Operando A | Operando B |
| :--- | :--- | :--- |
| `MUL`, `MULH`, `DIV`, `REM` | Com sinal | Com sinal |
| `MULHSU` | Com sinal | Sem sinal |
| `MULHU`, `DIVU`, `REMU` | Sem sinal | Sem sinal |

### 5.1. Multiplicação

Cada operando ganha um 33º bit, o seu sinal quando a instrução o lê com sinal e zero quando o lê sem sinal. Todos os multiplicadores são com sinal, de 33 por 33 bits, e a parte alta sai no modo da instrução, sem correção posterior. A latência não depende dos operandos.

| `MUL_IMPL` | Circuito | Latência (ciclos) |
| :--- | :--- | :---: |
| `FPGA_DSP` | Operador `*` e dois registradores, que a síntese leva para o bloco DSP | 3 |
| `ASIC_ITER` | Booth sequencial, um dígito por ciclo | 35 no radix 2, 19 no radix 4 |
| `ASIC_TREE` | Produtos parciais, árvore de Dadda e somador final | `MUL_STAGES` + 1 |
| `ASIC_SYNTH` | Operador `*` e `MUL_STAGES` registradores | `MUL_STAGES` + 1 |

Na `ASIC_TREE`, o radix 4 recodifica o multiplicador em 17 dígitos Booth e o radix 2 gera uma linha por bit. A extensão de sinal das linhas é substituída pelo bit de sinal invertido e por uma constante, e a árvore reduz a matriz a duas linhas com o menor número de somadores completos e meios somadores de cada nível. O somador final é o que a síntese escolhe. Os cortes de pipeline, além do registrador do produto, entram conforme `MUL_STAGES`.

| `MUL_STAGES` | Cortes internos |
| :---: | :--- |
| 1 | Nenhum |
| 2 | Antes do somador final |
| 3 | Depois dos produtos parciais e antes do somador final |
| 4 | Depois dos produtos parciais, no meio da árvore e antes do somador final |

Na `ASIC_SYNTH` os registradores ficam depois do `*`, e o aproveitamento deles depende do retiming da ferramenta de síntese.

### 5.2. Divisor Sequencial

O `iterative_divider` é restaurador e opera sobre o módulo dos operandos nas divisões com sinal e sobre os próprios valores nas sem sinal. A cada ciclo o resto parcial recebe o próximo bit do quociente (radix 2) ou os dois próximos (radix 4) e dele se subtrai o maior múltiplo do divisor que cabe. Antes das iterações, os grupos de bits nulos à esquerda do dividendo são pulados, e o número de iterações é o de grupos significativos.

| Estado | Ciclos | Operação |
| :--- | :--- | :--- |
| Início | 1 | Calcula o módulo dos operandos e os sinais dos resultados |
| Preparo | 1 | Calcula os múltiplos do divisor, conta os grupos significativos e alinha o dividendo |
| Cálculo | 0 a 32 no radix 2, 0 a 16 no radix 4 | Uma iteração por grupo |
| Ajuste de sinal | 1 | Aplica os sinais: o quociente é negado se os sinais dos operandos diferem, e o resto é negado se o dividendo é negativo |

Os casos especiais do manual são detectados no início e dispensam o cálculo.

| Condição | Quociente | Resto |
| :--- | :--- | :--- |
| Divisor igual a zero (com ou sem sinal) | `0xFFFFFFFF` | Dividendo |
| Dividendo $-2^{31}$ e divisor $-1$ (com sinal) | `0x80000000` | `0` |

### 5.3. Resultado

Cada operador sinaliza ocupado e concluído. O resultado final é escolhido pelo `funct3` guardado.

| Instrução | Fonte |
| :--- | :--- |
| `MUL` | Metade baixa do produto |
| `MULH`, `MULHSU`, `MULHU` | Metade alta do produto |
| `DIV`, `DIVU` | Quociente |
| `REM`, `REMU` | Resto |

O resultado é capturado num registrador no ciclo de conclusão e entregue ao estágio EX.

## 6. Parada do Pipeline

A `multdiv` mantém sua saída de parada ativa desde o ciclo do pulso de início, durante todo o cálculo e no ciclo de conclusão. O ciclo do pulso é coberto por um termo combinacional, de modo que a instrução para já no primeiro ciclo, e o restante vem de um flip-flop que guarda o ocupado do ciclo anterior. Assim, o pulso de conclusão não atravessa a lógica de parada do pipeline.

O `core` combina essa parada com as demais condições (ver a seção 2.4 de [ARCHITECTURE.md](../../pipeline/ARCHITECTURE.md)) e a conta no evento 1 do Zihpm. Os ciclos de parada são a latência da unidade mais um.

| Caso | Ciclos de parada |
| :--- | :---: |
| Multiplicação `FPGA_DSP` | 4 |
| Multiplicação `ASIC_ITER` | 36 no radix 2, 20 no radix 4 |
| Multiplicação `ASIC_TREE` e `ASIC_SYNTH` | `MUL_STAGES` + 2 |
| Divisão, com $n$ bits significativos no módulo do dividendo | $5 + n$ no radix 2, $5 + \lceil n / 2 \rceil$ no radix 4 |
| Divisão por zero ou estouro | 4 |
| Operação fundida (seção 7) | 3 |

O efeito da parada registrada no caminho crítico está em [STALL_REGISTRADO_DO_MULTDIV.md](../../timing/STALL_REGISTRADO_DO_MULTDIV.md).

## 7. Fusão de Pares

O manual recomenda executar `MULH[[S]U]` seguido de `MUL`, e `DIV[U]` seguido de `REM[U]`, como uma só operação. A entidade `muldiv_fusion` cumpre a recomendação guardando a última operação concluída por inteiro: os dois operandos, o `funct3` e o resultado completo (as duas metades do produto, ou o par quociente e resto).

### 7.1. Critério de Acerto

No ciclo seguinte ao pulso de início, com os operandos já travados no estágio EX, as condições abaixo precisam valer ao mesmo tempo, além de existir um registro válido.

| Condição | Detalhe |
| :--- | :--- |
| Mesmos valores | Os dois operandos têm os mesmos valores dos registrados, independentemente dos registradores de origem e de destino |
| Mesma família | Multiplicação, `DIV` com `REM`, ou `DIVU` com `REMU` |
| Outra operação | O `funct3` difere do registrado |
| Mesma leitura | Numa parte alta, as duas instruções leem os operandos com o mesmo valor: um operando negativo precisa ter o mesmo modo de sinal nas duas |

O `MUL` funde com qualquer multiplicação, porque a parte baixa não depende do sinal. A ordem que o manual recomenda funde sempre. Não fundem a repetição da mesma operação, valores diferentes, famílias diferentes, a divisão com sinal seguida da sem sinal, uma parte alta que lê um operando negativo com outro sinal e uma operação diferente intercalada, porque o registro guarda só a última.

### 7.2. Sequência

No acerto, a unidade em curso é interrompida e o resultado sai do registro um ciclo depois.

| Ciclo | Evento |
| :--- | :--- |
| 0 | Pulso de início |
| 1 | Comparação e acerto |
| 2 | Término, com o resultado vindo do registro |

O registro é válido a partir da primeira operação concluída e só o reset o invalida. Uma operação fundida não o altera. Cada operação fundida é contada no evento 9 do Zihpm.

## 8. Verificação Formal

As propriedades de `formal/muldiv_props.sv` verificam a `multdiv` inteira em largura de 4 bits, para os quatro circuitos de multiplicação e os dois radix do divisor, por BMC e cobertura: todo resultado, fundido ou não, é o dos operadores de referência, e a latência da multiplicação é fixa. As de `formal/muldiv_fusion_props.sv` verificam a `muldiv_fusion` em 32 bits: um modelo guarda a última operação concluída e as asserções exigem o acerto exatamente na regra da seção 7.1. Ver [FORMAL.md](../../formal/FORMAL.md).

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
