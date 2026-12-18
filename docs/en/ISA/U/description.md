# User mode: implementation in the Core

This document describes the user mode of the Core, without supervisor mode. The extension is turned on by the `ISA_U` constant of the `config_pkg` (default `false`), requires `ISA_ZICSR` and, when off, leaves the Core with machine mode only.

## 1. Reference

| Item | Value |
| :--- | :--- |
| Volume and section | II, sections 3.1.6, 3.1.11, 3.1.18 and 3.3 |
| Source | RISC-V manual, privileged architecture, version 20260120 |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Mode and transitions

The `csr_umode_bank` holds the current mode, which leaves reset as machine.

| Event | New mode | `mstatus` |
| :--- | :--- | :--- |
| Exception or interrupt | machine | `MPP` receives the previous mode |
| `MRET` | `MPP` | `MPP` becomes user and, when leaving machine mode, `MPRV` becomes 0 |
| Non-maskable interrupt | machine | unchanged |
| `MNRET` | `mnstatus.MNPP` | when leaving machine mode, `MPRV` becomes 0 |

`MPP` accepts only machine (`11`) and user (`00`), and any other written value becomes user. In user mode the machine interrupts are taken regardless of `mstatus.MIE`.

## 3. What user mode cannot do

These are illegal instructions in user mode:

1. an access to a CSR whose address asks for a higher level (bits 9 and 8 other than `00`);
2. a read of a counter (`cycle`, `time`, `instret`, `hpmcounterN` and the high halves) without its bit in `mcounteren`;
3. `MRET` and `MNRET`;
4. `WFI` when `mstatus.TW` is 1.

`ECALL` from user mode has cause 8 and from machine mode cause 11.

## 4. CSRs

| CSR | Address | Behaviour |
| :--- | :--- | :--- |
| `mstatus` | `0x300` | Gains `MPP`, `MPRV` and `TW` |
| `misa` | `0x301` | Gains the `U` bit (bit 20), which comes from `ISA_U` |
| `mcounteren` | `0x306` | `CY`, `TM` and `IR` with `Zicntr`, `HPMn` of the real counters with `Zihpm` |
| `menvcfg`, `menvcfgh` | `0x30A`, `0x31A` | Read zero and ignore writes, as no field exists without supervisor mode |

With `Sscofpmf`, `mhpmeventNh` gains the `UINH` bit (28), which inhibits counting in user mode.

## 5. Verification

The `make test-priv` target runs the same program on Spike and on the Core and compares the observations of each mode. The proof `formal/priv_props.sv` covers the privilege state and the access denial.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
