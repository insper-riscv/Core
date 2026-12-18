# Extensão Zbb: Implementação no Core

Este documento descreve como o Core executa as instruções da `Zbb`. O que o manual exige (codificação e semântica) está em [instructions.md](instructions.md).

## 1. Referência

| Item | Valor |
| :--- | :--- |
| Capítulo | 29, Bit Manipulation Extensions, seção 29.3 (Zbb), versão 1.0.0 |
| Fonte | Volume I do manual do RISC-V (ISA não privilegiada, versão 20260120), numeração sem a Introdução |
| Requisitos do manual | [instructions.md](instructions.md) |

## 2. Configuração

| Constante do `config_pkg` | Padrão | Efeito |
| :--- | :--- | :--- |
| `ISA_ZBB` | `false` | Instancia o decodificador no estágio ID e a unidade no estágio EX |

Desligada, as codificações que são só da extensão são instruções ilegais e a unidade não existe na elaboração. As três extensões juntas formam a [B](../B/description.md).

## 3. Estrutura

| Etapa | Entidade | Função |
| :--- | :--- | :--- |
| ID | `zbb_decode` | Reconhece a instrução e escolhe o código de operação |
| EX | `zbb_unit` | Calcula o resultado (combinacional) |
| EX | `bitmanip_units` | Junta as unidades de bits ligadas e escolhe o resultado |
| EX | `bitmanip_ex` | Registra o resultado e retém o pipeline nas operações lentas |

## 4. Decodificação no Estágio ID

O `zbb_decode` reivindica a palavra pelo `opcode`, `funct7`, `funct3` e, nas operações unárias, pelo campo `rs2`, e o `decode_hub` marca o bit da unidade no campo `unit`, com um código de operação próprio. Nas formas com imediato, o segundo operando é o campo `rs2` da instrução, que o `bitmanip_ex` lê do imediato de formato U que a `control_unit` deixa nesses casos.

## 5. Execução no Estágio EX

A unidade recebe os operandos depois do adiantamento, e o resultado segue o caminho normal até `rd`. As contagens são árvores de cinco níveis, o `ctz` usa a árvore do `clz` sobre os bits invertidos, e `min` e `max` dividem um comparador. As sete instruções divididas com a Zbkb (`andn`, `orn`, `xnor`, `rol`, `ror`, `rori` e `rev8`) são executadas pela unidade da Zbkb.

## 6. Parada do Pipeline

`clz`, `ctz` e `cpop` levam dois ciclos no estágio EX, com o resultado registrado no primeiro e o pipeline retido (`bitmanip_ex`); as demais levam um ciclo e não param o pipeline. A latência de cada instrução é fixa, qualquer que seja o dado.

## 7. Verificação

| Verificação | O que cobre |
| :--- | :--- |
| Testes de entidade do decodificador e da unidade | As codificações reivindicadas, as vizinhas que não são, e o resultado contra o modelo de referência |
| Testes do núcleo | Todas as instruções, o adiantamento e o operando vindo de um load, e a exceção de instrução ilegal com a extensão desligada |
| Prova formal `bitmanip_props.sv` | Para toda palavra de instrução e todo par de operandos, o que é reivindicado e o resultado |
| `tests/bitmanip/spike.py` | O modelo de referência contra o Spike |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
