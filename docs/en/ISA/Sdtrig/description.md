# Sdtrig: implementation in the Core

This document describes the debug triggers of the Core. The extension is turned on by the `ISA_SDTRIG` constant of `config_pkg` (default `false`), requires `ISA_ZICSR` and needs `DBG_TRIGGERS` greater than zero. When off, it generates no logic and its CSRs are illegal.

## 1. Reference

| Item | Value |
| :--- | :--- |
| Specification | *RISC-V Debug Specification* 1.0, chapter "Sdtrig" |
| Requirements | [instructions.md](instructions.md) |

## 2. Triggers

A trigger is a condition that, when it matches, keeps the instruction from executing and fires an action. `tselect` picks the trigger, and each index accepts only its type or type 15 (disabled).

| Index | Type | Condition |
| :--- | :--- | :--- |
| 0 to `DBG_TRIGGERS` - 1 | `mcontrol6` | PC of the instruction, or address of a load or store |
| `DBG_TRIGGERS` | `icount` | Number of executed instructions |
| `DBG_TRIGGERS` + 1 | `itrigger` | Interrupt taken with a cause picked in `tdata2` |
| `DBG_TRIGGERS` + 2 | `etrigger` | Exception taken with a cause picked in `tdata2` |

Action 0 raises the breakpoint exception (cause 3), with `mtval` holding the PC for execution and the effective address for loads and stores. Action 1 enters debug mode with `dcsr.cause` equal to 2, and only exists with `ISA_SDEXT` and on a trigger with `dmode`.

## 3. `mcontrol6` comparison

| Field | Behaviour |
| :--- | :--- |
| `match` 0 | Equal to `tdata2` |
| `match` 1 | Power of 2 range encoded in `tdata2` (NAPOT) |
| `match` 2 | Greater than or equal to `tdata2`, unsigned |
| `match` 3 | Less than `tdata2`, unsigned |
| `match` 4 or higher | Stored as 0 |
| `chain` | The trigger only fires if the next one also matches |
| `select`, `size`, `hit` | Zero: the comparison is by address, of any size |

The compared address is the first byte of the access. A debugger watching an object uses the NAPOT range or the chained pair.

## 4. Count, interrupt and exception

`icount` counts down once for each instruction that retires or ends in an exception, in the chosen modes, and when it reaches zero the trigger fires before the next instruction. The instruction that arms the trigger does not count. `itrigger` and `etrigger` fire before the first instruction of the handler.

## 5. M mode and `tcontrol`

A trigger with action 0 does not fire in M mode while `tcontrol.mte` is 0. Taking a trap saves `mte` in `mpte` and clears it, and `MRET` restores it, which keeps the handler from interrupting itself. Reset leaves `mte` at 0, and software turns it on.

## 6. Reservation by the debugger

Only debug mode writes `dmode`. M mode does not change `tdata1` or `tdata2` of a trigger with `dmode`, and an action 1 without `dmode` becomes 0.

## 7. Timing

The PC comparison starts from a register. The load and store address comparison uses the registered address, so an access waits one cycle in EX while some load or store trigger applies in the current mode. With no data trigger armed there is no wait.

## 8. Verification

| Target | What it checks |
| :--- | :--- |
| `tests/python/unittests/cores/sdtrig.py` | Exception action (execution, load, store, range, NAPOT, `icount`) and debug action (execution, store, `icount`, `etrigger`, `itrigger`, `dmode` protection) |
| `tests/priv/sdtrig.S` | The M and U mode firings compared with Spike |
| `tests/priv/sdtrig_c.S` and the 16 bit test of `cores/sdtrig.py` | Breakpoints on 16 bit instructions, at 0 and at 2 mod 4, and on a split 32 bit one, with both actions |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
