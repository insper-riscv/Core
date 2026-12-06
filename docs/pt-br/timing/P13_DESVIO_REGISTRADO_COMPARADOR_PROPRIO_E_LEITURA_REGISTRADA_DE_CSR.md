# Passo F.P13: desvio aplicado de um registrador, comparador próprio e leitura registrada de CSR

🌐 [Português](P13_DESVIO_REGISTRADO_COMPARADOR_PROPRIO_E_LEITURA_REGISTRADA_DE_CSR.md) · [English](../../en/timing/P13_DESVIO_REGISTRADO_COMPARADOR_PROPRIO_E_LEITURA_REGISTRADA_DE_CSR.md)

## 1. Resumo

| Caminho | Mudança | Efeito em ciclos |
| :--- | :--- | :--- |
| Da comparação do desvio em EX, pelo descarte do pipeline e pela escolha do PC | A decisão e o alvo são registrados, e o descarte e a carga do PC partem do registrador | Um ciclo a mais por desvio ou salto tomado |
| Dos operandos, pela ULA, até a decisão do desvio | O estágio EX compara os operandos num comparador próprio, fora da ULA | Nenhum |
| Dos contadores e da seleção de leitura de CSR até o resultado de EX e a escrita do CSR | O valor lido de qualquer CSR sai de um registrador (generic `registered_rdata` do `csr_file`) | Um ciclo a mais por instrução CSR |
| Do `minstret` até a escrita dos contadores de eventos | A escrita no banco do Zihpm modifica a leitura do próprio banco | Nenhum |
| Da ULA, pelos seletores de fonte, até o resultado de EX | O resultado da ULA entra num único E-OU final | Nenhum |
| Da comparação do desvio até o detector de trap | O desvio com alvo desalinhado espera um ciclo e o trap usa a condição registrada | Um ciclo a mais nesse desvio, que é sempre uma exceção quando tomado |
| Da ULA até o alvo do `JALR`, o `mtval` e o PC | O alvo do `JALR` sai direto do somador, com o bit 0 zerado | Nenhum |
| Da comparação do endereço de CSR, pelo detector de trap, até a escrita dos contadores | O reconhecimento do endereço sai de um registrador, capturado na espera do CSR | Nenhum além da espera da leitura |
| Do somador, pela classificação do endereço, até o bit de escrita permitida no EX/MEM | Cada região só de leitura registra o seu bit, e os dois são juntados depois do registrador | Nenhum |
| Do adiantamento, pela correção da parte alta do produto, até o registrador do resultado do M | A correção sai dos operandos capturados na partida da operação | Nenhum |

Os registradores `start_inhibit` do multiplicador e do divisor e o registro da parada do acesso desalinhado passam a ter reset, para o núcleo não depender de valor inicial de sinal.

## 2. Desvio aplicado de um registrador

Com $t$ a decisão de desvio ou salto de EX, $r$ o pipeline em avanço e $x$ um trap no mesmo ciclo,

$$ q_{n+1} = t_n \land r_n \land \neg x_n $$

e com $q = 1$ o PC carrega o alvo registrado, os registradores IF/ID, ID/EX e EX/MEM são esvaziados e a instrução que está em EX não escreve CSR, não acessa a memória, não inicia o multiplicador nem o divisor e não gera exceção.

## 3. Garantias e como são verificadas

| Garantia | Verificação |
| :--- | :--- |
| O comportamento do núcleo é o mesmo, com os ciclos a mais da tabela | Testes de núcleo e perfis do Core |
| O alvo do `JALR` é a soma com o bit 0 zerado | Teste do estágio EX `test_branch_decisions_and_targets` |
| Cada leitura de CSR custa um ciclo | Teste de núcleo `test_every_csr_read_costs_one_cycle` |
| Uma interrupção continua abortando a instrução em EX, também na espera de um CSR | Prova formal `stage_ex_irq_props` (indução de profundidade 6) e testes de núcleo de interrupção |
| Uma exceção de MEM não fica presa na espera de um CSR | Teste de núcleo `CoreMemTrapEx` |

## 4. Medição

Plataforma `doom` do Insper-RISC-V, perfil com M, Zicclsm, Zicntr, Zihpm (29 contadores), Zifencei, Zimop, Zicond, Zihintntl, Zihintpause, interrupções, Sscofpmf e exceções de acesso, núcleo e busca a 100 MHz, Quartus Prime 25.1 Lite, sementes 1, 2, 3, 6, 11 e 13. A coluna conta as sementes com todos os slacks não negativos em todos os cantos. A base é a `main` com e sem este passo e o registrador do bit de validade da cache de dados do Memory.

| Placa | Sem o passo | Com o passo |
| :--- | :--- | :--- |
| DE2-115 | 0 de 6 (pior setup de -2,73 ns) | 6 de 6 (pior setup de +0,04 ns) |
| DE0-CV | 4 de 6 (pior setup de -0,10 ns) | 6 de 6 (pior setup de +0,54 ns) |

Na DE0-CV, o `-timedemo demo1` do DOOM leva 377,5 s sem o passo (CPI 2,23) e 390,4 s com ele (CPI 2,32), com o mesmo CRC do último quadro.

Sobre o Insper-RISC-V com o submódulo Platform e a mesma configuração, sem o corte da correção do produto fecham 4 de 6 sementes na DE2-115 (pior setup de -0,26 ns), e com ele fecham 6 de 6 (pior setup de +0,05 ns).

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../../LICENSE).
