# Zbc Extension: Implementation in the Core

This document describes how the Core executes the `Zbc` instructions. What the manual requires (encoding and semantics) is in [instructions.md](instructions.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 29, Bit Manipulation Extensions, section 29.4 (Zbc), version 1.0.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbered without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

| `config_pkg` constant | Default | Effect |
| :--- | :--- | :--- |
| `ISA_ZBC` | `false` | Instantiates the decoder in the ID stage and the unit in the EX stage |
| `ISA_ZBKC` | `false` | Must be on, as Zbc contains it |

When off, the encodings that belong only to the extension are illegal instructions and the unit does not exist in the elaboration.

## 3. Structure

| Stage | Entity | Function |
| :--- | :--- | :--- |
| ID | `zbc_decode` | Recognizes the instruction and picks the operation code |
| EX | `zbc_unit` | Computes the result (combinational) |
| EX | `bitmanip_units` | Joins the enabled bit units and selects the result |
| EX | `bitmanip_ex` | Registers the result and holds the pipeline for the slow operations |

## 4. Decoding in the ID Stage

`zbc_decode` claims the word by `opcode`, `funct7`, `funct3` and, in the unary operations, the `rs2` field, and `decode_hub` sets the bit of the unit in the `unit` field, with its own operation code. In the immediate forms, the second operand is the `rs2` field of the instruction, which `bitmanip_ex` reads from the U-format immediate that the `control_unit` leaves in those cases.

## 5. Execution in the EX Stage

The unit receives the operands after forwarding, and the result follows the normal path to `rd`. An XOR matrix computes the 64-bit product and the instruction picks the slice. Zbkc has `clmul` and `clmulh` and uses the same unit; `ISA_ZBC` requires `ISA_ZBKC`, which it contains, and adds `clmulr`.

## 6. Pipeline Stall

The instruction takes two cycles in the EX stage: the result goes to a register in the first one, the pipeline is held and the register delivers it in the second (`bitmanip_ex`). The latency is fixed, whatever the data. A wait already done stays valid while something else holds the pipeline, and an exception of the MEM stage cancels it.

## 7. Verification

| Check | What it covers |
| :--- | :--- |
| Entity tests of the decoder and of the unit | The claimed encodings, the neighboring ones that are not claimed, and the result against the reference model |
| Core tests | Every instruction, forwarding and the operand coming from a load, and the illegal-instruction exception with the extension off |
| Formal proof `bitmanip_props.sv` | For every instruction word and every operand pair, what is claimed and the result |
| `tests/bitmanip/spike.py` | The reference model against Spike |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
