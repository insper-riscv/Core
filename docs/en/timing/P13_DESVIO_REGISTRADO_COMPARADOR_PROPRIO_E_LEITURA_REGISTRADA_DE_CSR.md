# Step F.P13: branch applied from a register, own comparator and registered CSR read

🌐 [Português](../../pt-br/timing/P13_DESVIO_REGISTRADO_COMPARADOR_PROPRIO_E_LEITURA_REGISTRADA_DE_CSR.md) · [English](P13_DESVIO_REGISTRADO_COMPARADOR_PROPRIO_E_LEITURA_REGISTRADA_DE_CSR.md)

## 1. Summary

| Path | Change | Effect in cycles |
| :--- | :--- | :--- |
| From the branch comparison in EX, through the pipeline flush and the PC choice | The decision and the target are registered, and the flush and the PC load start at the register | One more cycle per taken branch or jump |
| From the operands, through the ALU, to the branch decision | The EX stage compares the operands in its own comparator, outside the ALU | None |
| From the counters and the CSR read selection to the EX result and the CSR write | The value read from any CSR comes from a register (generic `registered_rdata` of `csr_file`) | One more cycle per CSR instruction |
| From `minstret` to the write of the event counters | A write to the Zihpm bank modifies the read of the bank itself | None |
| From the ALU, through the source selectors, to the EX result | The ALU result enters a single final AND-OR | None |
| From the branch comparison to the trap detector | A branch with a misaligned target waits one cycle and the trap uses the registered condition | One more cycle for that branch, which is always an exception when taken |
| From the ALU to the `JALR` target, `mtval` and the PC | The `JALR` target comes straight from the adder, with bit 0 cleared | None |
| From the CSR address comparison, through the trap detector, to the counter writes | The address recognition comes from a register, captured during the CSR wait | None besides the wait of the read |
| From the adder, through the address classification, to the write permission bit in EX/MEM | Each read-only region registers its own bit, and both are joined after the register | None |
| From forwarding, through the high-part correction of the product, to the M result register | The correction comes from the operands captured at the start of the operation | None |

The `start_inhibit` registers of the multiplier and of the divider and the registered stall of the misaligned access have a reset, so the core does not depend on any signal initial value.

## 2. Branch applied from a register

With $t$ the branch or jump decision of EX, $r$ the pipeline advancing and $x$ a trap in the same cycle,

$$ q_{n+1} = t_n \land r_n \land \neg x_n $$

and with $q = 1$ the PC loads the registered target, the IF/ID, ID/EX and EX/MEM registers are emptied and the instruction in EX writes no CSR, accesses no memory, starts neither the multiplier nor the divider and raises no exception.

## 3. Guarantees and how they are verified

| Guarantee | Verification |
| :--- | :--- |
| The core behaves the same, with the extra cycles of the table | Core tests and Core profiles |
| The `JALR` target is the sum with bit 0 cleared | EX stage test `test_branch_decisions_and_targets` |
| Every CSR read costs one cycle | Core test `test_every_csr_read_costs_one_cycle` |
| An interrupt still aborts the instruction in EX, also during the wait of a CSR | Formal proof `stage_ex_irq_props` (induction of depth 6) and core interrupt tests |
| A MEM exception does not get stuck in the wait of a CSR | Core test `CoreMemTrapEx` |

## 4. Measurement

The `doom` platform of Insper-RISC-V, profile with M, Zicclsm, Zicntr, Zihpm (29 counters), Zifencei, Zimop, Zicond, Zihintntl, Zihintpause, interrupts, Sscofpmf and access faults, core and fetch at 100 MHz, Quartus Prime 25.1 Lite, seeds 1, 2, 3, 6, 11 and 13. The column counts the seeds with every slack non-negative in every corner. The base is `main` with and without this step and the registered valid bit of the Memory data cache.

| Board | Without the step | With the step |
| :--- | :--- | :--- |
| DE2-115 | 0 of 6 (worst setup -2.73 ns) | 6 of 6 (worst setup +0.04 ns) |
| DE0-CV | 4 of 6 (worst setup -0.10 ns) | 6 of 6 (worst setup +0.54 ns) |

On the DE0-CV, the DOOM `-timedemo demo1` takes 377.5 s without the step (CPI 2.23) and 390.4 s with it (CPI 2.32), with the same CRC of the last frame.

On Insper-RISC-V with the Platform submodule and the same configuration, without the product correction cut 4 of 6 seeds close on the DE2-115 (worst setup -0.26 ns), and with it 6 of 6 close (worst setup +0.05 ns).

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
