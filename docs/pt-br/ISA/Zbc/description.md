# Extensão Zbc: Implementação no Core

Este documento descreve como o Core executa as instruções da `Zbc`. O que o manual exige (codificação e semântica) está em [instructions.md](instructions.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 29, Bit Manipulation Extensions, seção 29.4 (Zbc), versão 1.0.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante do `config_pkg` | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZBC` | `false` | Instancia o decodificador no estágio ID e a unidade no estágio EX |
| `ISA_ZBKC` | `false` | Precisa estar ligada, pois a Zbc a contém |

Desligada, as codificações que são só da extensão são instruções ilegais e a unidade não existe na elaboração.

## 3. Estrutura

| Etapa | Entidade | Função |
| :--- | :--- | :--- |
| ID | `zbc_decode` | Reconhece a instrução e escolhe o código de operação |
| EX | `zbc_unit` | Calcula o resultado (combinacional) |
| EX | `bitmanip_units` | Junta as unidades de bits ligadas e escolhe o resultado |
| EX | `bitmanip_ex` | Registra o resultado e retém o pipeline nas operações lentas |

## 4. Decodificação no Estágio ID

O `zbc_decode` reivindica a palavra pelo `opcode`, `funct7`, `funct3` e, nas operações unárias, pelo campo `rs2`, e o `decode_hub` marca o bit da unidade no campo `unit`, com um código de operação próprio. Nas formas com imediato, o segundo operando é o campo `rs2` da instrução, que o `bitmanip_ex` lê do imediato de formato U que a `control_unit` deixa nesses casos.

## 5. Execução no Estágio EX

A unidade recebe os operandos depois do adiantamento, e o resultado segue o caminho normal até `rd`. Uma matriz de OU exclusivo calcula o produto de 64 bits e a instrução escolhe a fatia. A Zbkc tem `clmul` e `clmulh` e usa a mesma unidade; `ISA_ZBC` exige `ISA_ZBKC`, que ela contém, e acrescenta `clmulr`.

## 6. Parada do Pipeline

A instrução leva dois ciclos no estágio EX: o resultado vai a um registrador no primeiro, o pipeline fica retido e o registrador o entrega no segundo (`bitmanip_ex`). A latência é fixa, qualquer que seja o dado. A espera já feita continua valendo enquanto outro motivo retém o pipeline, e uma exceção do estágio MEM a cancela.

## 7. Verificação

| Verificação | O que cobre |
| :--- | :--- |
| Testes de entidade do decodificador e da unidade | As codificações reivindicadas, as vizinhas que não são, e o resultado contra o modelo de referência |
| Testes do núcleo | Todas as instruções, o adiantamento e o operando vindo de um load, e a exceção de instrução ilegal com a extensão desligada |
| Prova formal `bitmanip_props.sv` | Para toda palavra de instrução e todo par de operandos, o que é reivindicado e o resultado |
| `tests/bitmanip/spike.py` | O modelo de referência contra o Spike |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
