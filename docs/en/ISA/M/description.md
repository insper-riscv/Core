# M Extension: Implementation in the Core

This document describes how the Core executes the `M` instructions. What the manual requires (encoding and semantics) is in [instructions.md](instructions.md). Multiplication is shared with `Zmmul`, and the multipliers are described in [Zmmul](../Zmmul/description.md).

## 1. Reference

| Item | Value |
| :--- | :--- |
| Chapter | 11, M Extension for Integer Multiplication and Division, version 2.0 |
| Source | Volume I of the RISC-V manual (unprivileged ISA, version 20260120), numbered without the Introduction |
| Manual requirements | [instructions.md](instructions.md) |

## 2. Configuration

The constants of the `config_pkg` choose what is instantiated.

| Constant | Default | Values | Effect |
| :--- | :--- | :--- | :--- |
| `ISA_M` | `false` | `true`, `false` | Instantiates the decoder, the multiplier and the divider (8 instructions) |
| `MUL_IMPL` | `FPGA_DSP` | `FPGA_DSP`, `ASIC_ITER`, `ASIC_TREE`, `ASIC_SYNTH` | Multiplier circuit |
| `MUL_RADIX` | 2 | 2, 4 | Radix of the Booth recoder of `ASIC_ITER` and `ASIC_TREE` |
| `MUL_STAGES` | 2 | 1 to 4 | Pipeline stages of `ASIC_TREE` and `ASIC_SYNTH` |
| `DIV_RADIX` | 2 | 2, 4 | Radix of the divider |

A value out of range, `MUL_RADIX` 4 outside `ASIC_ITER` and `ASIC_TREE`, or `MUL_STAGES` other than 2 outside `ASIC_TREE` and `ASIC_SYNTH` stop the elaboration.

The decoder and the execution unit are generated when `ISA_ZMMUL` is `true`, and the divider only when `ISA_M` is `true`. As M contains Zmmul, `ISA_M` requires `ISA_ZMMUL`, and the elaboration fails without it. The profile without division turns on only `ISA_ZMMUL`, described in [Zmmul](../Zmmul/description.md). Profile names never carry the two extensions together (see the [README](../../../../README.en.md)).

## 3. Structure

| Stage | Entity | Function |
| :--- | :--- | :--- |
| ID | `m_decode` | Recognizes the extension instruction and drives the controls |
| EX | `multdiv` | Extends the operands, coordinates the operation, selects the result and raises the pipeline stall |
| EX | `dsp_multiplier_rv32` | Product by the `*` operator, for `FPGA_DSP` and `ASIC_SYNTH` |
| EX | `booth_multiplier_rv32` | Sequential Booth, for `ASIC_ITER` |
| EX | `tree_multiplier` | Dadda tree, for `ASIC_TREE`, with `partial_products`, `dadda_level` and `dots_cut` |
| EX | `mul_pipe_ctrl` | Timeline of the pipelined multipliers |
| EX | `iterative_divider` | Quotient and remainder (division instructions) |
| EX | `muldiv_fusion` | Keeps the last operation for pair fusion |

## 4. Decoding in the ID Stage

The decoder claims the instruction when the `opcode` is the register-register one, `funct7` is `0000001` and `funct3` belongs to the implemented operations. On claiming it, it drives three controls.

| Control | Value | Effect |
| :--- | :--- | :--- |
| Selection of the multiply and divide unit result | `1` | The EX stage uses the unit result instead of the ALU |
| Write to `rd` | `1` | The result is written to the register file |
| Operand A | `rs1` | The first operand comes from `rs1` |

The decoder division parameter takes the value of `ISA_M`. Without division (`Zmmul` profile), only the `funct3` values with bit 2 at zero are claimed, that is, the four multiplications.

### 4.1. Disabled Instructions

When an instruction with `funct7 = 0000001` is not claimed, either because neither extension is enabled or because the `funct3` is a division in the `Zmmul` profile, the control unit flags it as illegal. The ID stage only cancels that flag for instructions the decoder claimed. Without both extensions, the EX stage does not instantiate the unit, and its stall and result are tied to zero.

## 5. Execution in the EX Stage

`multdiv` generates a start pulse in the first cycle in which a valid extension instruction enters the EX stage, keeps the `funct3` from that pulse on and drives the multiplier (bit 2 of `funct3` at zero) or the divider (bit 2 at one). The operands are the values of `rs1` and `rs2` with data forwarding already applied.

The `funct3` says which operands are signed.

| Instructions | Operand A | Operand B |
| :--- | :--- | :--- |
| `MUL`, `MULH`, `DIV`, `REM` | Signed | Signed |
| `MULHSU` | Signed | Unsigned |
| `MULHU`, `DIVU`, `REMU` | Unsigned | Unsigned |

### 5.1. Multiplication

Each operand gains a 33rd bit, its sign when the instruction reads it as signed and zero when it reads it as unsigned. Every multiplier is signed, 33 by 33 bits, and the high half comes out in the mode of the instruction, with no later correction. The latency does not depend on the operands.

| `MUL_IMPL` | Circuit | Latency (cycles) |
| :--- | :--- | :---: |
| `FPGA_DSP` | `*` operator and two registers, which synthesis moves into the DSP block | 3 |
| `ASIC_ITER` | Sequential Booth, one digit per cycle | 35 in radix 2, 19 in radix 4 |
| `ASIC_TREE` | Partial products, Dadda tree and final adder | `MUL_STAGES` + 1 |
| `ASIC_SYNTH` | `*` operator and `MUL_STAGES` registers | `MUL_STAGES` + 1 |

In `ASIC_TREE`, radix 4 recodes the multiplier into 17 Booth digits and radix 2 generates one row per bit. The sign extension of the rows is replaced by the inverted sign bit and a constant, and the tree reduces the matrix to two rows with the smallest number of full and half adders of each level. The final adder is the one synthesis chooses. The pipeline cuts, besides the product register, follow `MUL_STAGES`.

| `MUL_STAGES` | Internal cuts |
| :---: | :--- |
| 1 | None |
| 2 | Before the final adder |
| 3 | After the partial products and before the final adder |
| 4 | After the partial products, in the middle of the tree and before the final adder |

In `ASIC_SYNTH` the registers sit after the `*`, and how much they help depends on the retiming of the synthesis tool.

### 5.2. Sequential Divider

`iterative_divider` is a restoring divider that works on the magnitude of the operands in signed divisions and on the values themselves in unsigned ones. In each cycle the partial remainder receives the next quotient bit (radix 2) or the next two (radix 4), and the largest multiple of the divisor that fits is subtracted from it. Before the iterations, the groups of leading zero bits of the dividend are skipped, and the number of iterations is that of significant groups.

| State | Cycles | Operation |
| :--- | :--- | :--- |
| Start | 1 | Computes the magnitude of the operands and the signs of the results |
| Preparation | 1 | Computes the multiples of the divisor, counts the significant groups and aligns the dividend |
| Compute | 0 to 32 in radix 2, 0 to 16 in radix 4 | One iteration per group |
| Sign adjustment | 1 | Applies the signs: the quotient is negated if the operand signs differ, and the remainder is negated if the dividend is negative |

The manual special cases are detected at the start and skip the computation.

| Condition | Quotient | Remainder |
| :--- | :--- | :--- |
| Divisor equal to zero (signed or unsigned) | `0xFFFFFFFF` | Dividend |
| Dividend $-2^{31}$ and divisor $-1$ (signed) | `0x80000000` | `0` |

### 5.3. Result

Each operator signals busy and done. The final result is selected by the kept `funct3`.

| Instruction | Source |
| :--- | :--- |
| `MUL` | Low half of the product |
| `MULH`, `MULHSU`, `MULHU` | High half of the product |
| `DIV`, `DIVU` | Quotient |
| `REM`, `REMU` | Remainder |

The result is captured in a register in the completion cycle and delivered to the EX stage.

## 6. Pipeline Stall

`multdiv` keeps its stall output active from the start pulse cycle, throughout the computation and in the completion cycle. The pulse cycle is covered by a combinational term, so the instruction stalls already in the first cycle, and the rest comes from a flip-flop that keeps the busy of the previous cycle. Thus the completion pulse does not cross the pipeline stall logic.

The `core` combines this stall with the other conditions (see section 2.4 of [ARCHITECTURE.md](../../pipeline/ARCHITECTURE.md)) and counts it in Zihpm event 1. The stall cycles are the latency of the unit plus one.

| Case | Stall cycles |
| :--- | :---: |
| `FPGA_DSP` multiplication | 4 |
| `ASIC_ITER` multiplication | 36 in radix 2, 20 in radix 4 |
| `ASIC_TREE` and `ASIC_SYNTH` multiplication | `MUL_STAGES` + 2 |
| Division, with $n$ significant bits in the magnitude of the dividend | $5 + n$ in radix 2, $5 + \lceil n / 2 \rceil$ in radix 4 |
| Division by zero or overflow | 4 |
| Fused operation (section 7) | 3 |

The effect of the registered stall on the critical path is in [STALL_REGISTRADO_DO_MULTDIV.md](../../timing/STALL_REGISTRADO_DO_MULTDIV.md).

## 7. Pair Fusion

The manual recommends executing `MULH[[S]U]` followed by `MUL`, and `DIV[U]` followed by `REM[U]`, as a single operation. The `muldiv_fusion` entity fulfills the recommendation by keeping the last operation completed in full: the two operands, the `funct3` and the full result (the two halves of the product, or the quotient and remainder pair).

### 7.1. Hit Criterion

In the cycle after the start pulse, with the operands already latched in the EX stage, the conditions below must hold at once, besides a valid record existing.

| Condition | Detail |
| :--- | :--- |
| Same values | Both operands have the same values as the recorded ones, regardless of the source and destination registers |
| Same family | Multiplication, `DIV` with `REM`, or `DIVU` with `REMU` |
| Other operation | The `funct3` differs from the recorded one |
| Same reading | For a high half, both instructions read the operands as the same values: a negative operand needs the same sign mode in both |

`MUL` fuses with any multiplication, because the low half does not depend on the sign. The order that the manual recommends always fuses. The following do not fuse: repetition of the same operation, different values, different families, signed division followed by unsigned, a high half that reads a negative operand with another sign, and a different operation in between, because the record keeps only the last one.

### 7.2. Sequence

On a hit, the running unit is interrupted and the result comes out of the record one cycle later.

| Cycle | Event |
| :--- | :--- |
| 0 | Start pulse |
| 1 | Comparison and hit |
| 2 | Completion, with the result taken from the record |

The record is valid from the first completed operation on and only reset invalidates it. A fused operation does not change it. Each fused operation is counted in Zihpm event 9.

## 8. Formal Verification

The properties in `formal/muldiv_props.sv` verify the whole `multdiv` in a 4-bit width, for the four multiplication circuits and both divider radices, by BMC and cover: every result, fused or not, is that of the reference operators, and the multiplication latency is fixed. The ones in `formal/muldiv_fusion_props.sv` verify `muldiv_fusion` in 32 bits: a model keeps the last completed operation, and the assertions require a hit exactly under the rule of section 7.1. See [FORMAL.md](../../formal/FORMAL.md).

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../../LICENSE).
