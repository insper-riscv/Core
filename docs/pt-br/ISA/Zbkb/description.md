# Zbkb: Implementação no Core

Este documento descreve como o Core executa as instruções da `Zbkb`. O que o manual exige está em [instructions.md](instructions.md).

## 1. Configuração

A constante `ISA_ZBKB` do `config_pkg` (padrão `false`) instancia o decodificador no estágio ID, pelo `decode_hub`, e a unidade no estágio EX, pelo `bitmanip_ex`. Desligada, as codificações que são só dela são instruções ilegais.

## 2. Decodificação e operandos

O decodificador `zbkb_decode` reivindica a instrução e marca o bit da unidade dela no campo `unit`, com um código de operação próprio. Nas formas com imediato, o segundo operando é o campo `rs2` da instrução, que o `bitmanip_ex` lê do imediato de formato U que a `control_unit` deixa nesses casos.

## 3. Execução

A unidade é combinacional, recebe os operandos depois do adiantamento e leva um ciclo no estágio EX, sem parar o pipeline. Rotações por deslocador em barril e permutações fixas de fios. A mesma unidade atende as instruções divididas com a Zbb; sem `ISA_ZBKB`, ela só gera essas.

## 4. Verificação

| Verificação | O que cobre |
| :--- | :--- |
| Testes de entidade do decodificador e da unidade | As codificações reivindicadas, as vizinhas que não são, e o resultado contra o modelo de referência |
| Testes do núcleo | Todas as instruções, o adiantamento e o operando vindo de um load, e a exceção de instrução ilegal com a extensão desligada |
| Prova formal `bitmanip_props.sv` | Para toda palavra de instrução e todo par de operandos, o que é reivindicado e o resultado |
| `tests/bitmanip/spike.py` | O modelo de referência contra o Spike |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
