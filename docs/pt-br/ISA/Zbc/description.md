# Zbc: Implementação no Core

Este documento descreve como o Core executa as instruções da `Zbc`. O que o manual exige está em [instructions.md](instructions.md).

## 1. Configuração

A constante `ISA_ZBC` do `config_pkg` (padrão `false`) instancia o decodificador no estágio ID, pelo `decode_hub`, e a unidade no estágio EX, pelo `bitmanip_ex`. Desligada, as codificações que são só dela são instruções ilegais.

## 2. Decodificação e operandos

O decodificador `zbc_decode` reivindica a instrução e marca o bit da unidade dela no campo `unit`, com um código de operação próprio. Nas formas com imediato, o segundo operando é o campo `rs2` da instrução, que o `bitmanip_ex` lê do imediato de formato U que a `control_unit` deixa nesses casos.

## 3. Execução

A unidade é combinacional, recebe os operandos depois do adiantamento e leva dois ciclos no estágio EX: o resultado vai a um registrador no primeiro, o pipeline fica retido e o registrador entrega o resultado no segundo (`bitmanip_ex`). A latência é fixa, qualquer que seja o dado. Uma matriz de OU exclusivo calcula o produto de 64 bits e a instrução escolhe a fatia. A Zbkc tem `clmul` e `clmulh` e usa a mesma unidade, com `ISA_ZBKC`; `ISA_ZBC` exige `ISA_ZBKC`, que ela contém, e acrescenta `clmulr`.

## 4. Verificação

| Verificação | O que cobre |
| :--- | :--- |
| Testes de entidade do decodificador e da unidade | As codificações reivindicadas, as vizinhas que não são, e o resultado contra o modelo de referência |
| Testes do núcleo | Todas as instruções, o adiantamento e o operando vindo de um load, e a exceção de instrução ilegal com a extensão desligada |
| Prova formal `bitmanip_props.sv` | Para toda palavra de instrução e todo par de operandos, o que é reivindicado e o resultado |
| `tests/bitmanip/spike.py` | O modelo de referência contra o Spike |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../../LICENSE).
