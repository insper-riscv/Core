# Zbb: Implementation in the Core

This document describes how the Core executes the `Zbb` instructions. What the manual requires is in [instructions.md](instructions.md).

## 1. Configuration

The `config_pkg` constant `ISA_ZBB` (default `false`) instantiates the decoder in the ID stage, through `decode_hub`, and the unit in the EX stage, through `bitmanip_ex`. When off, the encodings that belong only to it are illegal instructions. With `ISA_ZBA`, `ISA_ZBB` and `ISA_ZBS` all on, the derived constant `CAP_B` is `true`, the B bit of `misa` (bit 1) reads 1 and the profile name and the `-march` carry the letter `B`.

## 2. Decoding and operands

The `zbb_decode` decoder claims the instruction and sets the bit of its unit in the `unit` field, with its own operation code. In the immediate forms, the second operand is the `rs2` field of the instruction, which `bitmanip_ex` reads from the U-format immediate that the `control_unit` leaves in those cases.

## 3. Execution

The unit is combinational, receives the operands after forwarding and takes one cycle in the EX stage, without stalling the pipeline, except `clz`, `ctz` and `cpop`, which wait one more cycle: the result goes to a register in the first, the pipeline is held and the register delivers the result in the second (`bitmanip_ex`). The latency is fixed, whatever the data. The counts are five-level trees, `ctz` uses the `clz` tree on the reversed bits, and `min` and `max` share a comparator. The first seven instructions are executed by the Zbkb unit.

## 4. Verification

| Check | What it covers |
| :--- | :--- |
| Entity tests of the decoder and of the unit | The claimed encodings, the neighboring ones that are not claimed, and the result against the reference model |
| Core tests | Every instruction, forwarding and the operand coming from a load, and the illegal-instruction exception with the extension off |
| Formal proof `bitmanip_props.sv` | For every instruction word and every operand pair, what is claimed and the result |
| `tests/bitmanip/spike.py` | The reference model against Spike |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
