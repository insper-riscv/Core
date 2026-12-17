# Step F.P14: slow bit operations with one more cycle

🌐 [Português](../../pt-br/timing/P14_BITS_OPERACAO_LENTA_COM_UM_CICLO_A_MAIS.md) · [English](P14_BITS_OPERACAO_LENTA_COM_UM_CICLO_A_MAIS.md)

## 1. Summary

| Path | Change | Effect in cycles |
| :--- | :--- | :--- |
| From the forwarded operands, through the counts of `clz`, `ctz` and `cpop` and the carry-less multiplication of Zbc, to the EX result | The result goes to a register in the first cycle, the pipeline is held, and the register delivers the result in the second (`bitmanip_ex`) | One more cycle for `clz`, `ctz`, `cpop`, `clmul`, `clmulr` and `clmulh` |
| From the operation code, through the choice between `ctz` and `clz`, to the count tree | The `ctz` tree is in parallel with the `clz` one, and the code only picks the result | None |
| From the operation code, through the choice between signed and unsigned comparison, to the result of `min` and `max` | The two comparators are in parallel, and the code only picks the result | None |
| From the `cpop` count, through the result selector of the Zbb unit, to the OR of the EX result | The slow operations leave on a separate port (`o_slow`), so the selector of the fast ones does not see them | None |

The other bit instructions (Zba, Zbs, Zbkb, Zbkx and the rest of Zbb) take one cycle, like an ALU instruction. The latency of each operation is fixed, whatever the data, as Zbkc, Zbkb and Zbkx require.

## 2. Wait of the slow operation

With $s$ the slow instruction in EX, $d$ the wait already done and $x$ the discard by the MEM exception,

$$ w = s \land \neg d \land \neg x $$

and with $w = 1$ the pipeline is held and the computed result goes to the register $q$. In the next cycle $d = 1$, the wait drops and the EX result is $q$. While another reason holds the pipeline, $d$ stays at 1 (the wait register is $w \lor (d \land \neg r)$, with $r$ the pipeline advancing), so the instruction does not wait again.

## 3. Guarantees and how they are checked

| Guarantee | Check |
| :--- | :--- |
| The result of each instruction is the one of the manual, on the fast and the slow outputs | Formal proofs `bitmanip_props` and `bitmanip_ex_props` and entity tests of `bitmanip_units` |
| Only the six slow operations wait, once, and the result only appears after the wait | Entity test of `bitmanip_ex` |
| A MEM exception cancels the wait, and a wait already done survives a pipeline hold | Entity tests of `bitmanip_ex` |
| The core executes every instruction, with the wait, also with forwarding and loads | Core tests `CoreBitmanip*` |

## 4. Measurement

Insper-RISC-V (`main` of 2026-12-16, with the Platform of `main`), `de0-cv` platform at 100 MHz, profile with M, Zicclsm, Zicntr, Zihpm, Zifencei, Zimop, Zicond, Zihintntl, Zihintpause, interrupts, Sscofpmf and access faults, Quartus Prime 25.1 Lite on a lab workstation, seed 5. The baseline is the `main` of the Core without the bit extensions. The domain is the core one, and the corner is the 85 C one.

| Core | Setup slack at 100 MHz | Core Fmax | ALMs |
| :--- | :--- | :--- | :--- |
| `main`, no bits | +1.443 ns | 116.9 MHz | 8069 |
| All bit operations in one cycle | +0.374 ns | 103.9 MHz | 9445 |
| With the wait of the slow ones (this step) | +0.640 ns | 106.8 MHz | 9359 |

Without the wait, the worst path went through the `cpop` count, which the result selection of Zbb tied to the OR of EX even when the instruction was not of Zbb. With the step, the worst path is the one of the rotation, of the `min` and `max` comparison or of `xperm`, between +0.6 and +0.9 ns depending on the seed; Zba stays at +1.45 ns, like `main`. What remains is the cost of six more terms in the OR of the EX result, which only goes away with one more cycle in every bit instruction.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
