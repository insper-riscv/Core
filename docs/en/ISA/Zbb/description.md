# Zbb Extension: Implementation in the Core

This document describes how the Core executes the `Zbb` instructions. What the manual requires (encoding and semantics) is in [instructions.md](instructions.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 29, Bit Manipulation Extensions, section 29.3 (Zbb), version 1.0.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbered without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| `config_pkg` constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZBB` | `false` | Instantiates the decoder in the ID stage and the unit in the EX stage |

When off, the encodings that belong only to the extension are illegal instructions and the unit does not exist in the elaboration. The three extensions together make up [B](../B/description.md).

## 3. Structure

| Stage | Entity | Function |
| :--- | :--- | :--- |
| ID | `zbb_decode` | Recognizes the instruction and picks the operation code |
| EX | `zbb_unit` | Computes the result (combinational) |
| EX | `bitmanip_units` | Joins the enabled bit units and selects the result |
| EX | `bitmanip_ex` | Registers the result and holds the pipeline for the slow operations |

## 4. Decoding in the ID Stage

`zbb_decode` claims the word by `opcode`, `funct7`, `funct3` and, in the unary operations, the `rs2` field, and `decode_hub` sets the bit of the unit in the `unit` field, with its own operation code. In the immediate forms, the second operand is the `rs2` field of the instruction, which `bitmanip_ex` reads from the U-format immediate that the `control_unit` leaves in those cases.

## 5. Execution in the EX Stage

The unit receives the operands after forwarding, and the result follows the normal path to `rd`. The counts are five level trees, `ctz` uses the tree of `clz` on the reversed bits, and `min` and `max` share a comparator. The seven instructions shared with Zbkb (`andn`, `orn`, `xnor`, `rol`, `ror`, `rori` and `rev8`) run on the Zbkb unit.

## 6. Pipeline Stall

`clz`, `ctz` and `cpop` take two cycles in the EX stage, with the result registered in the first one and the pipeline held (`bitmanip_ex`); the others take one cycle and do not stall the pipeline. The latency of each instruction is fixed, whatever the data.

## 7. Verification

| Check | What it covers |
| :--- | :--- |
| Entity tests of the decoder and of the unit | The claimed encodings, the neighboring ones that are not claimed, and the result against the reference model |
| Core tests | Every instruction, forwarding and the operand coming from a load, and the illegal-instruction exception with the extension off |
| Formal proof `bitmanip_props.sv` | For every instruction word and every operand pair, what is claimed and the result |
| `tests/bitmanip/spike.py` | The reference model against Spike |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
