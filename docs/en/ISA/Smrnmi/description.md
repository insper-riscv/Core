# Smrnmi: implementation in the Core

This document describes the resumable non-maskable interrupt of the Core. The extension is turned on by the `ISA_SMRNMI` constant of the `config_pkg` (default `false`) and requires `ISA_ZICSR`.

## 1. Reference

| Item | Value |
| :--- | :--- |
| Volume and section | II, chapter 8, "Smrnmi" Extension for Resumable Non-Maskable Interrupts, version 1.0 |
| Source | RISC-V manual, privileged architecture, version 20260120 |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Input and vectors

| Item | Value |
| :--- | :--- |
| Input | `i_nmi` of the `core` top, level sensitive and in the core clock domain |
| NMI vector | generic `nmi_vector`, default `0x00000004` |
| Vector of exceptions with `NMIE` at 0 | generic `nmi_exc_vector`, default `0x00000008` |

The code at reset therefore needs a jump at each vector, or the generics need to point elsewhere.

## 3. CSRs

| CSR | Address | Behaviour |
| :--- | :--- | :--- |
| `mnscratch` | `0x740` | Free for the handler |
| `mnepc` | `0x741` | PC of the aborted instruction, with bit 0 zero and bit 1 writable only with `ISA_ZCA` |
| `mncause` | `0x742` | Read and write; the NMI stores only the interrupt bit (`0x80000000`) |
| `mnstatus` | `0x744` | `NMIE` (bit 3) and `MNPP` (bits 12 and 11) |

## 4. Rules

1. `NMIE` leaves reset as 0. While it is 0, the NMI and every interrupt are masked, and `MPRV` is ignored.
2. Software can only set `NMIE`. Taking the NMI clears it, and `MNRET` sets it again.
3. The NMI has priority over exceptions and interrupts, aborts the instruction in EX without retiring it and does not change `mstatus`, `mepc` or `mcause`.
4. An exception with `NMIE` at 0 updates `mepc`, `mcause`, `mtval` and `mstatus` as usual and goes to `nmi_exc_vector`.
5. `MNRET` only exists in machine mode and returns to `mnepc`, in the mode of `MNPP`.

## 5. What the software must do

The startup code must install both vectors and then set `mnstatus.NMIE` with `csrsi 0x744, 8`. Without that no interrupt is served.

## 6. Verification

The `make test-priv` target compares the CSRs and `MNRET` with Spike and drives the `i_nmi` input in its own simulation, which Spike does not cover. The proofs `formal/rnmi_props.sv` and `formal/trap_priv_props.sv` cover the state and the priority.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
