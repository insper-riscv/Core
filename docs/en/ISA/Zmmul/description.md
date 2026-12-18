# Zmmul: Implementation in the Core

This document describes how the Core executes the `Zmmul` instructions. What the manual requires is in [instructions.md](instructions.md). The decoder, the execution unit, the pipeline stall and the pair fusion are shared with `M` and are in [M](../M/description.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 11, M Extension, section 11.1.3 (Zmmul, version 1.0) |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbered without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| Constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZMMUL` | `false` | Instantiates the decoder and the multiplier, without the divider (4 instructions) |

The divider is instantiated only with `ISA_M`, so `ISA_ZMMUL = true` with `ISA_M = false` gives the profile without division. `ISA_M` requires `ISA_ZMMUL`, and profile names never carry the two extensions together (see the [README](../../../../README.en.md)).

## 3. Decoding without Division

The division parameter of the decoder receives the value of `ISA_M`. Without division, only the `funct3` values with bit 2 at zero are claimed, that is, the four multiplications. An instruction with `funct7 = 0000001` and a division `funct3` is not claimed, and the control unit marks it illegal. The rest of the decoding is in [M](../M/description.md).

## 4. Multipliers

The `MUL_IMPL` constant chooses the multiplier, and the circuits, the cycles of each one and the extension of the operands to 33 bits are in section 5.1 of [M](../M/description.md). `Zmmul` uses the same ones, with the same parameters.

## 5. Pipeline Stall

The stall cycles are the latency of the multiplier plus one, and the stall logic is in [M](../M/description.md).

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
