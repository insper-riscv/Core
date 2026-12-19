# 1. RV32 Pipeline Extension Contract

## 1. Contract Scope

The RISC-V specification defines the architectural semantics of each instruction (opcodes, `funct3`/`funct7` fields, and register effects). The extension contract defines how the hardware of an extension (`M/`, `Zicsr/`, `Zifencei/`) connects to the pipeline stages (`core/`) without coupling the base logic (`src/shared/` and `src/I-E/`) to the internal details of each extension.

Each extension resides in its own folder and is enabled by a boolean constant of the `config_pkg` (`ISA_M`, `ISA_ZMMUL`, `ISA_ZICSR`, `ISA_ZIFENCEI`, `ISA_ZICOND`, `ISA_ZIMOP`, `ISA_ZIHINTNTL`, `ISA_ZIHINTPAUSE`, `MEM_L1D`, among others). When the corresponding constant is `false`, the instructions that only that extension defines are illegal encodings (cause 2 with Zicsr; without Zicsr, section 5 of [contract 2](02-barramento-e-memoria.md)). The `Zihintntl` and `Zihintpause` hints are RV32I instructions and remain without effect.

The stages instantiate the unit of each extension directly with `entity work`, without a `component` declaration. For that reason every profile analyzes the files of all extensions, and a generic set to `false` removes the unit from the elaboration.

## 2. Pipeline Integration Rules

### 2.1. Decoding in the ID Stage

The ID stage instantiates a single block, the master decoder `decode_hub`, which decodes nothing: it instantiates the base control unit (RV32I only) and one decoder per execution unit of each enabled extension, and joins what they return.

```text
stage_id
  decode_hub
    control_unit          RV32I, always present
    m_decode              M or Zmmul
    zicond_decode         Zicond
    zimop_decode          Zimop
    csr_decode            Zicsr
    fencei_decode         Zifencei
    zihintntl_decode      Zihintntl
    zihintpause_decode    Zihintpause
    zba_decode            Zba
    zbb_decode            Zbb
    zbs_decode            Zbs
    zbkb_decode           Zbkb
    zbc_decode            Zbc
    zbkx_decode           Zbkx
```

Every decoder returns the same record, `decode_t`, from the `decode_pkg` package:

| Field | What it says |
| :--- | :--- |
| `claim` | The instruction belongs to this decoder |
| `hint` | A hint that runs as a `NOP` and writes no register |
| `unit` | Execution unit, one bit per unit (ALU, multiply and divide, CSR, conditional zero, instruction synchronization) |
| `set_op`, `op` | The operation replaces the one chosen by the base control unit |
| `set_opcode`, `opcode` | The opcode seen by the later stages |
| `uses_rd`, `uses_rs1`, `uses_rs2` | Instruction fields that are registers |
| `we_rd` | The instruction writes `rd` |
| `sel_pc_rs1` | The first operand is `rs1` |
| `hold_rs1` | Hazard detection waits for the load on `rs1` even though the instruction does not read it |

| Extension | Decoder | Claim condition | What the record carries |
| :--- | :--- | :--- | :--- |
| `M` | `src/M/m_decode.vhd` | `opcode = OPCODE_OP` and `funct7 = FUNCT7_MULDIV` | Multiply and divide unit, reads `rs1` and `rs2`, writes `rd` |
| `Zicond` | `src/Zicond/zicond_decode.vhd` | `opcode = OPCODE_OP`, `funct7 = FUNCT7_ZICOND` and `funct3` equal to `"101"` or `"111"` | Conditional zero unit, the code of the instruction in `op`, reads `rs1` and `rs2`, writes `rd` |
| `Zicsr` | `src/Zicsr/csr_decode.vhd` | `opcode = OPCODE_SYSTEM` and `funct3` neither `"000"` nor `"100"` | CSR unit, writes `rd`, reads `rs1` when `funct3(2) = '0'` |
| `Zimop` | `src/Zimop/zimop_decode.vhd` | `opcode = OPCODE_SYSTEM`, `funct3 = "100"` and the fixed fields of `mop.r.n` and `mop.rr.n` (see [Zimop](../ISA/Zimop/instructions.md)) | ALU unit, operation `ALU_BGEU` (zero result), opcode `OPCODE_OP_IMM`, writes `rd` |
| `Zifencei` | `src/Zifencei/fencei_decode.vhd` | `opcode = OPCODE_MISC_MEM` and `funct3 = FUNCT3_FENCE_I` | Instruction synchronization unit |
| `Zihintntl` | `src/Zihintntl/zihintntl_decode.vhd` | `add x0, x0, x2` to `x5` (see [Zihintntl](../ISA/Zihintntl/instructions.md)) | Only `hint` |
| `Zihintpause` | `src/Zihintpause/zihintpause_decode.vhd` | The word `0x0100000F` (see [Zihintpause](../ISA/Zihintpause/instructions.md)) | Only `hint` |
| `Zba` | `src/Zba/zba_decode.vhd` | `opcode = OPCODE_OP`, `funct7 = 0010000` | Unit of the extension, with a code in `op` |
| `Zbb` | `src/Zbb/zbb_decode.vhd` | `clz`, `ctz`, `cpop`, `sext.b`, `sext.h`, `zext.h`, `orc.b`, `min`, `max` | Unit of the extension, with a code in `op` |
| `Zbs` | `src/Zbs/zbs_decode.vhd` | `bclr`, `bext`, `binv`, `bset` | Unit of the extension, with a code in `op` |
| `Zbkb` | `src/Zbkb/zbkb_decode.vhd` | `andn`, `orn`, `xnor`, `rol`, `ror`, `rori`, `rev8`, `brev8`, `pack`, `packh`, `zip`, `unzip` | Unit of the extension, with a code in `op` |
| `Zbc` | `src/Zbc/zbc_decode.vhd` | `opcode = OPCODE_OP`, `funct7 = 0000101`, `funct3 = 001` to `011` | Unit of the extension, with a code in `op` |
| `Zbkx` | `src/Zbkx/zbkx_decode.vhd` | `opcode = OPCODE_OP`, `funct7 = 0010100` | Unit of the extension, with a code in `op` |

Join rules:

1. The extension records are joined by OR, so a decoder with neither `claim` nor `hint` returns the whole record at zero.
2. An instruction that nobody claims is illegal. The exception is the `SYSTEM` class, which the `trap_unit` judges.
3. The same instruction never has two owners. The ID stage checks it with an `assert` every cycle, and the formal proof of `decode_hub` checks every 32-bit word.
4. A hint is an RV32I encoding, which still belongs to the base control unit.

A new extension comes with its decoder and one instance in `decode_hub`, without editing the ID stage.

### 2.2. Permitted Pipeline Effects

The record of the decoder follows the pipeline: hazard detection uses the register read fields, and the `reg_id_ex` register carries the `unit` field to the EX stage. `stage_ex` tells the top level, per execution unit, what it asks of the pipeline, and `src/core/core.vhd` joins the bits without naming any extension:

1. **Stall of the whole pipeline (`o_unit_hold`):** the multiplication or division in progress, the CSR instruction that waits for the registered read, the slow bit operation (`clz`, `ctz`, `cpop` and those of Zbc, one more cycle, in the bit of its unit) and the branch that waits for the registered condition (ALU bit). The `mis_stall` of Zicclsm, which belongs to the MEM stage, adds to the stall.
2. **Hold of the instruction in EX (`o_unit_drain`):** the earlier stages stop and MEM drains, as in the `FENCE.I` that waits for the data cache flush.
3. **Discard of the instructions behind (`o_unit_flush`):** flushes `reg_if_id` and `reg_id_ex` and redirects the PC to `o_redirect_pc`, as in a completed `FENCE.I`.

The exception return (`o_mret_take`) and the take of an exception or interrupt (`o_trap_take`) belong to machine mode and have their own signals. Both flush `reg_if_id` and `reg_id_ex` and redirect the PC, and the exception also flushes `reg_ex_mem`, so the faulting instruction changes neither registers nor memory.

### 2.3. Result Path and Forwarding

In the EX stage (`src/core/stage_ex.vhd`), the `unit` field selects the result: that of the ALU or that of the multiply and divide unit, the CSR bank or the conditional zero unit or that of the bit manipulation units (joined in `src/core/bitmanip_ex.vhd`), which are merged into `o_final_result`. `JAL` and `JALR` deliver `PC + 4`. As a result, the value traverses `reg_ex_mem` and `reg_mem_wb` and is served by the forwarding network (`forwarding_unit`) without special paths in the register file.

## 3. Specification per Extension

### 3.1. M Extension (`src/M/multdiv.vhd`)

The `multdiv` unit encapsulates the multiplier chosen by the `mul_impl` generic (`dsp_multiplier_rv32`, `booth_multiplier_rv32` or `tree_multiplier`), the `iterative_divider` and the start and hold control logic. In `stage_ex` the generics `mul_impl`, `mul_radix`, `mul_stages` and `div_radix` receive the constants `MUL_IMPL`, `MUL_RADIX`, `MUL_STAGES` and `DIV_RADIX`, and an invalid combination stops the elaboration. The multipliers have the same ports, signed operands of `data_width` + 1 bits, the product in two halves and the start, abort and done pulses:

| `multdiv` port | Direction | Behavior |
| :--- | :--- | :--- |
| `i_clk`, `i_rst` | `in` | Main clock and active-high reset (`'1'`) |
| `i_valid`, `i_is_muldiv` | `in` | Indicate a valid M-extension instruction present in the EX stage |
| `i_funct3` | `in` | Selects the operation (`MUL`, `MULH`, `MULHSU`, `MULHU`, `DIV`, `DIVU`, `REM`, `REMU`) and is latched internally at the start of the calculation |
| `i_a`, `i_b` | `in` | `rs1` and `rs2` operands already resolved by the forwarding multiplexers |
| `o_result` | `out` | 32-bit result registered on the clock edge where `o_done = '1'` |
| `o_busy` | `out` | Asserts combinationally on the start cycle itself (*eager stall*) and stays `'1'` throughout the iteration cycles |
| `o_done` | `out` | 1-cycle pulse at the end of the calculation |
| `o_stall` | `out` | Active while `o_busy = '1'` or `o_done = '1'`, keeping the pipeline held until `o_result` is captured |
| `o_fused` | `out` | 1-cycle pulse at the end of an operation fused with the previous one (the result of the pair comes from the `muldiv_fusion` record, with no new calculation) |

### 3.2. Zicsr Extension and Exceptions (`src/Zicsr/csr_file.vhd` and `src/Zicsr/trap_unit.vhd`)

The `rv32im_zicsr` profile enables `ISA_ZICSR = true`. The CSR file and trap unit operate in the EX stage:

| Aspect | Specification |
| :--- | :--- |
| CSR read | Registered: every CSR instruction waits one cycle in EX (the CSR bit of `o_unit_hold`), and `o_rdata` returns the value prior to the instruction's write |
| CSR write | Committed on the rising clock edge when `i_commit = i_unit(UNIT_CSR) and i_valid and i_pipe_run = '1'` with no active exception; `CSRRW`/`CSRRWI` always write, whereas `CSRRS`/`CSRRC` and their immediate forms write only if `i_src_zero = '0'` |
| Write operand | `ex_fwd_rs1_val` for register instructions (`i_funct3(2) = '0'`) or the 5-bit `i_rs1_idx` zero-extended to 32 bits for immediate forms (`i_funct3(2) = '1'`) |
| Load-use hazard | The base control unit sets `hold_rs1` on every `SYSTEM`, inserting stall cycles when it is preceded by a load to the register in the `rs1` bits |
| Illegal access | `csr_file` asserts `o_illegal = '1'` for unimplemented CSR addresses or effective write attempts to read-only CSRs (`i_addr[11:10] = "11"`) |
| `misa` | Reads RV32I, plus the M extension (bit 12) when `ISA_M = true`; Zmmul has no bit of its own; writes are ignored |
| Interrupts | With `PRIV_M_INTERRUPTS = true`, `mip` mirrors the ports `i_irq_software`, `i_irq_timer` and `i_irq_external`, `mie` holds bits 3, 7 and 11, and the `trap_unit` takes the highest-priority interrupt (external, software, timer) on the instruction in EX when `mstatus.MIE`, the `mie` bit and the `mip` bit are `1` (see [Zicsr](../ISA/Zicsr/description.md)); without the constant, `mie` and `mip` read zero and ignore writes |
| Not implemented | The counters `cycle`, `time` and `instret` exist only with `ISA_ZICNTR = true`, and without it an access is an illegal CSR access |

Synchronous exceptions detected by `trap_unit` (at most one per instruction, with top-to-bottom priority). Causes 4 and 6 come from the instance in the MEM stage when `ISA_ZICSR = true`, one cycle after the others, and take precedence over the instruction in EX. The `control_unit` flags an undefined encoding in the ID stage, `m_decode` clears the flag for the M instructions, and the flag reaches EX through `reg_id_ex`. Without `ISA_ZICSR` there is no trap unit, and an undefined encoding executes as a `NOP`:

| Code (`o_cause`) | Exception | Value written to `mtval` (`o_tval`) |
| ---: | :--- | :--- |
| `0` | Taken branch or jump target address with bits `[1:0] /= "00"` | Misaligned target address (`i_cf_target`) |
| `2` | Unsupported `SYSTEM` instruction (`funct3 = "100"`, `SRET`, `SFENCE.VMA`, or `ECALL`/`EBREAK`/`MRET`/`WFI` with `rd /= x0` or `rs1 /= x0`), illegal CSR access (`i_csr_illegal = '1'`), or any encoding that RV32IM does not define (`i_illegal = '1'`: a reserved opcode, an invalid `funct3` or `funct7`, all zeros, all ones, a compressed encoding, or `FENCE.I` when `ISA_ZIFENCEI = false`) | `0x00000000` |
| `3` | Breakpoint (`EBREAK`, `imm12 = 0x001`) | `0x00000000` |
| `4` | Misaligned Load effective address that the hardware does not run: outside the main memory (Boot memory and direct instruction memory), with the two words in different regions (for example, the end of the data memory and the range above it), or any misaligned load with `ISA_ZICCLSM = false` | Effective address (`i_ea`) |
| `6` | Misaligned Store effective address that the hardware does not run, under the same conditions as cause 4 | Effective address (`i_ea`) |
| `11` | Machine-mode environment call (`ECALL`, `imm12 = 0x000`) | `0x00000000` |

When taking an interrupt (`o_take = '1'` and `o_irq = '1'`), `o_cause` carries the `mcause` of the interrupt (bit 31 at `1`), `o_tval` is zero, `mepc` receives the PC of the instruction in EX, which is aborted and redone on return, and the PC jumps to `mtvec` (or to `BASE + 4 x cause` in vectored mode). The interrupt has priority over any exception and over `MRET`, and does not abort `FENCE.I`.

When taking an exception (`o_take = '1'`), `mepc` receives the instruction's PC, `mcause` receives `o_cause`, `mtval` receives `o_tval`, `mstatus.MPIE` receives `mstatus.MIE`, `mstatus.MIE` is cleared, and the PC jumps to `mtvec`. On `MRET` (`0x30200073`), `mstatus.MIE` restores `mstatus.MPIE`, `mstatus.MPIE` receives `'1'`, and the PC jumps to `mepc`. The `WFI` instruction (`0x10500073`) executes as a `NOP`.

Machine-mode CSRs implemented:

| Address | Name | Access | Reset Value | Mask / Implemented fields |
| :--- | :--- | :--- | :--- | :--- |
| `0x300` | `mstatus` | Read-write | `0x00001800` | `MPP` (bits `[12:11]`) hardwired to `"11"`; `MIE` (bit 3) and `MPIE` (bit 7) writable |
| `0x301` | `misa` | Read-only | `0x40000100` | RV32 (`MXL = 1`) with the `I` extension; `ISA_M` adds bit 12 (`0x40001100`); with `RVE` true the base is `E` (`0x40000010`, or `0x40001010` with `M`) |
| `0x304`, `0x344` | `mie`, `mip` | `mie` RW, `mip` RO | `0x00000000` | With `PRIV_M_INTERRUPTS`, bits 3, 7 and 11 (`mie` writes, `mip` mirrors the lines); the others hardwired to zero. Without the generic, all bits hardwired to zero |
| `0x305` | `mtvec` | Read-write | `0x00000000` | `BASE` in bits `[31:2]` and `MODE` in bit 0, which only writes with `PRIV_M_INTERRUPTS` (vectored); bit 1 is hardwired to `0`. In vectored mode bits `[5:2]` of `BASE` read zero |
| `0x723` to `0x73F` | `mhpmevent3h` to `mhpmevent31h` | Read and write | `0x00000000` | Only with `ISA_SSCOFPMF`: `OF` (bit 31) and `MINH` (bit 30) of the counter with the same index; without the constant the address is nonexistent. Bit 13 of `mie` and `mip` is `LCOFIE` and `LCOFIP` ([Sscofpmf](../ISA/Sscofpmf/description.md)) |
| `0x320` | `mcountinhibit` | Read and write | `0x00000000` | `CY` (bit 0) and `IR` (bit 2) writable; bits 3 to 31 belong to Zihpm and read zero without it |
| `0xB00`, `0xB02`, `0xB80`, `0xB82` | `mcycle`, `minstret`, `mcycleh`, `minstreth` | Read and write | `0x00000000` | 64 bits, with or without Zicntr |
| `0x323` to `0x33F`, `0xB03` to `0xB1F`, `0xB83` to `0xB9F` | `mhpmevent3` to `mhpmevent31`, `mhpmcounter3` to `mhpmcounter31` and the high halves | Read and write | `0x00000000` | Fixed at zero without Zihpm ([Zihpm](../ISA/Zihpm/description.md)) |
| `0x310` | `mstatush` | Read-write | `0x00000000` | All bits hardwired to zero |
| `0x340`, `0x342`, `0x343` | `mscratch`, `mcause`, `mtval` | Read-write | `0x00000000` | Full 32 bits |
| `0x341` | `mepc` | Read-write | `0x00000000` | Bits `[1:0]` hardwired to `"00"` |
| `0xF11`..`0xF15` | `mvendorid`, `marchid`, `mimpid`, `mhartid`, `mconfigptr` | Read-only | `0x00000000` | Read constantly as zero |

### 3.3. Zifencei Extension (`src/Zifencei/fencei_unit.vhd`)

The `rv32im_zicsr_zifencei` profile enables `ISA_ZIFENCEI = true`:

| Aspect | Behavior |
| :--- | :--- |
| Instruction fetch from a region served by the bus (instruction memory with `MEM_INSTR_ON_BUS`, data memory with `MEM_DATA_ON_BUS`, or outside the three regions) | The IF stage asserts `o_ic_sel = '1'` and reads `i_ic_data`. While `i_ic_ready = '0'`, the PC goes back to fetching the same address and `o_instr_valid = '0'` injects bubbles into `reg_if_id`, while EX, MEM, and WB continue advancing |
| `FENCE.I` execution without D-cache (`MEM_L1D = false`) | When `FENCE.I` is valid in EX and `i_base_run = '1'`, `o_take` pulses for 1 cycle, asserting `o_ic_inval = '1'`, flushing `IF/ID` and `ID/EX`, and redirecting the PC to $\text{PC} + 4$ |
| `FENCE.I` execution with write-back D-cache (`MEM_L1D = true`) | The unit holds the instruction in EX for one cycle, so that the older stores leave MEM and reach the cache, emits a pulse on `o_dc_flush` (`o_flush_req`) and holds `o_busy = '1'` (freezing PC, `IF/ID`, and `ID/EX` and injecting bubbles into `EX/MEM`) until `i_dc_done = '1'` is received, which the cache may raise in the very cycle of the pulse on `o_dc_flush` or in any later cycle, at which point it pulses `o_take = '1'` and invalidates the I-cache |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
