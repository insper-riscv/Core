# Zcmt: Boot Fragment

The fragment `src/Zcmt/boot.inc` clears the `jvt` CSR. The inclusion contract, the order and the registers used are in [04-contrato-de-boot.md](../../contracts/04-contrato-de-boot.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Macro | `RV_ISA_ZCMT` |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), chapter 28, section 28.14.3 |
| Temporary register | None |

## 2. State Left

| CSR | Value | Reason |
| :--- | :--- | :--- |
| `jvt` | 0 | No program inherits the table of an earlier run |

The table belongs to each program. Whoever uses it writes `jvt` at start, as described in section 7 of [description.md](description.md).

## 3. Size

It is 1 instruction (4 bytes), with no temporary register.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
