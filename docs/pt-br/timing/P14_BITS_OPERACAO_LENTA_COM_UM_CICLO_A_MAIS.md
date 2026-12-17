# Passo F.P14: operações lentas de bits com um ciclo a mais

🌐 [Português](P14_BITS_OPERACAO_LENTA_COM_UM_CICLO_A_MAIS.md) · [English](../../en/timing/P14_BITS_OPERACAO_LENTA_COM_UM_CICLO_A_MAIS.md)

## 1. Resumo

| Caminho | Mudança | Efeito em ciclos |
| :--- | :--- | :--- |
| Dos operandos adiantados, pela contagem de `clz`, `ctz` e `cpop` e pela multiplicação sem transporte da Zbc, até o resultado de EX | O resultado vai a um registrador no primeiro ciclo, o pipeline fica retido, e o registrador entrega o resultado no segundo (`bitmanip_ex`) | Um ciclo a mais por `clz`, `ctz`, `cpop`, `clmul`, `clmulr` e `clmulh` |
| Do código de operação, pela escolha entre o `ctz` e o `clz`, até a árvore de contagem | A árvore do `ctz` fica em paralelo à do `clz`, e o código só escolhe o resultado | Nenhum |
| Do código de operação, pela escolha entre comparação com e sem sinal, até o resultado do `min` e do `max` | Os dois comparadores ficam em paralelo, e o código só escolhe o resultado | Nenhum |
| Da contagem de `cpop`, pelo seletor de resultado da unidade Zbb, até o E-OU do resultado de EX | As operações lentas saem em uma porta à parte (`o_slow`), então o seletor das rápidas não as vê | Nenhum |

As demais instruções de bits (Zba, Zbs, Zbkb, Zbkx e o resto da Zbb) levam um ciclo, como uma instrução da ULA. A latência de cada operação é fixa, qualquer que seja o dado, como a Zbkc, a Zbkb e a Zbkx exigem.

## 2. Espera da operação lenta

Com $s$ a instrução lenta em EX, $d$ a espera já feita e $x$ o descarte pela exceção de MEM,

$$ w = s \land \neg d \land \neg x $$

e com $w = 1$ o pipeline fica retido e o resultado calculado vai ao registrador $q$. No ciclo seguinte $d = 1$, a espera cai e o resultado de EX é $q$. Enquanto outro motivo retém o pipeline, $d$ fica em 1 (o registrador de espera vale $w \lor (d \land \neg r)$, com $r$ o pipeline em avanço), para a instrução não esperar de novo.

## 3. Garantias e como são verificadas

| Garantia | Verificação |
| :--- | :--- |
| O resultado de cada instrução é o do manual, nas saídas rápida e lenta | Provas formais `bitmanip_props` e `bitmanip_ex_props` e testes de entidade do `bitmanip_units` |
| Só as seis operações lentas esperam, uma vez, e o resultado só aparece depois da espera | Teste de entidade do `bitmanip_ex` |
| Uma exceção de MEM cancela a espera, e a espera feita sobrevive a uma retenção do pipeline | Testes de entidade do `bitmanip_ex` |
| O núcleo executa todas as instruções, com a espera, também com adiantamento e load | Testes de núcleo `CoreBitmanip*` |

## 4. Medição

Insper-RISC-V (`main` de 2026-12-16, com o Platform da `main`), plataforma `de0-cv` a 100 MHz, perfil com M, Zicclsm, Zicntr, Zihpm, Zifencei, Zimop, Zicond, Zihintntl, Zihintpause, interrupções, Sscofpmf e exceções de acesso, Quartus Prime 25.1 Lite numa estação do laboratório, semente 5. A base é a `main` do Core sem as extensões de bits. O domínio é o do núcleo, e o canto é o de 85 C.

| Núcleo | Slack de setup a 100 MHz | Fmax do núcleo | ALMs |
| :--- | :--- | :--- | :--- |
| `main`, sem bits | +1,443 ns | 116,9 MHz | 8069 |
| Todas as de bits em um ciclo | +0,374 ns | 103,9 MHz | 9445 |
| Com a espera das lentas (este passo) | +0,640 ns | 106,8 MHz | 9359 |

Sem a espera, o pior caminho passava pela contagem do `cpop`, que a seleção do resultado da Zbb ligava ao E-OU de EX mesmo sem a instrução ser dela. Com o passo, o pior caminho é o da rotação, da comparação do `min` e `max` ou do `xperm`, entre +0,6 e +0,9 ns conforme a semente; a Zba fica em +1,45 ns, como a `main`. O que resta é o custo de seis termos a mais no E-OU do resultado de EX, que só sai com um ciclo a mais em todas as instruções de bits.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
