# 2. Bus Interface and Memory Map

## 1. Processor Address Map

The limits of the instruction address space (IF stage) and of the data address space (MEM and WB stages) reach the stages as constants of the `config_pkg`, which `riscv-tools` generates from the `platform.yaml` of each platform. The core knows only three regions, the Boot memory and the instruction and data memories. The package `src/shared/mem_map_consts.vhd` holds the functions the stages use to decide the region of an address from these constants.

| `config_pkg` constant | Default | Region it delimits |
| :--- | :--- | :--- |
| `BOOT_MEMORY_BASE`, `BOOT_MEMORY_END` | `0`, `0x00001000` | The Boot memory occupies `[0, 2**BOOT_MEMORY_BITS)`, that is `0x00000000 .. 0x00000FFF` by default, and is always reached through the direct port |
| `INSTR_BASE`, `INSTR_END` | `0x00001000`, `0x00008000` | Range of the instruction memory in bytes, with the exclusive end (`0x00001000 .. 0x00007FFF` by default); it must have a positive size and start after the Boot memory |
| `MEM_INSTR_ON_BUS` | `false` | False, the instruction memory is reached through the direct port of the core, of fixed latency and with no handshake; true, through the bus (`o_ext_*` and the instruction port), on or off the chip |
| `DATA_BASE`, `DATA_END` | `0x00008000`, `0x40000000` | Range of the data memory in bytes, with the exclusive end (`0x00008000 .. 0x3FFFFFFF` by default); it starts after the instruction memory |
| `MEM_DATA_ON_BUS` | `false` | False, the data memory is reached through the direct port (`o_dmem_*`); true, through the bus (`o_ext_*`) |
| `MEM_L1I`, `MEM_L1D` | `false` | The instruction cache requires `MEM_INSTR_ON_BUS` and the data cache requires `MEM_DATA_ON_BUS`; `check_config` refuses the other combinations |

The path of an access follows the region, not the role of the access:

| Region | Fetch, load or store |
| :--- | :--- |
| Boot memory | Direct port |
| Instructions | Direct port with `MEM_INSTR_ON_BUS` false, bus with it true |
| Data | Direct port with `MEM_DATA_ON_BUS` false, bus with it true |
| Outside the three regions, up to `ADDR_BITS` | Bus (external port); with no slave that takes the address, the external port answers an error |
| Above `ADDR_BITS` | No path: the access is not issued |

Addresses, the PC and the address arithmetic stay at `XLEN` bits, and the physical bus can be narrower, with the `ADDR_BITS` width of the `config_pkg`. An address above it is not cut down to an address that exists. With `PRIV_ACCESS_FAULTS`, a load and a store raise the access fault (causes 5 and 7, with the whole address in `mtval`) and a fetch raises the instruction fault (cause 1). Without it, the store is discarded, the load reads zero and the fetch delivers the zero word, which is an illegal instruction. The `o_ex_ea` port carries only the low bits of the address in EX, for a cache to read its RAMs early, and starts no transaction. With `ADDR_BITS` equal to `XLEN` there is no address above the space, and this check generates no logic.

The role of the access only chooses the cache, and only when the region is on the bus: the fetch goes through the instruction cache and the load and store through the data cache. Each region comes from comparing the address with constant limits, and the bases that are powers of 2 become bit tests in synthesis. The core has no peripheral window or external window: the interconnect, outside the core, decodes the peripherals.

The Boot memory and the instruction memory are read-only, so a store to them raises the store access fault (cause 7, with `PRIV_ACCESS_FAULTS`). An instruction fetch is valid only in the Boot memory, in the instruction memory and, with `MEM_DATA_ON_BUS`, in the data memory (through the instruction cache); elsewhere, `PRIV_ACCESS_FAULTS` raises the instruction access fault (cause 1). The hardware misaligned access serves the main memory, which is everything that is neither the Boot memory nor the direct instruction memory, and does not cross the end of a region with a path of its own.

## 2. Instruction Fetch Interfaces (IF Stage)

The IF stage (`src/core/stage_if.vhd`) presents the current PC address on `o_if_addr` with `o_if_rden = '1'` and selects the instruction by the region of the address:

| `core` top-level port | Direction | Address region | Description |
| :--- | :--- | :--- | :--- |
| `o_if_addr` | `out` (`addr_st`) | All | Byte address of the current Program Counter |
| `o_if_addr_nx` | `out` (`addr_st`) | All | Address the instruction memories read on this cycle's edge (the next cycle's PC with the `early_fetch_addr` generic, otherwise the current PC) |
| `o_if_rden` | `out` | All | Instruction read enable (fixed at `'1'`) |
| `i_boot_memory_data` | `in` | Boot memory | 32-bit instruction word returned by the Boot memory |
| `i_imem_data` | `in` | Instruction memory with `MEM_INSTR_ON_BUS` false | 32-bit instruction word returned by port 1 of the instruction memory |
| `o_ic_sel` | `out` | Bus | Indicates that the current PC points to the region served by the external instruction cache (the instruction memory with `MEM_INSTR_ON_BUS`, the data memory with `MEM_DATA_ON_BUS` and whatever lies outside the three regions) |
| `i_ic_data` | `in` | Bus | 32-bit instruction word supplied by the external instruction cache |
| `i_ic_ready` | `in` | Bus | Signals that `i_ic_data` holds the valid instruction for `o_if_addr`; while it is `'0'` with `o_ic_sel = '1'`, the PC goes back to fetching the same address and `reg_if_id` receives a bubble (`i_valid = '0'`) |
| `o_ic_inval` | `out` | Cache control | 1-cycle pulse generated on the completion of a `FENCE.I` instruction to invalidate the external instruction cache |

## 3. Data Memory Interfaces (MEM and WB Stages)

In the MEM stage (`src/core/stage_mem.vhd`), the effective address computed in the EX stage is routed to one of the three data interfaces. In the WB stage (`src/core/stage_wb.vhd`), the corresponding data read is selected and aligned by the `src/I-E/extender_dmem.vhd` module.

### 3.1. Instruction Memory Data Port (Boot memory and direct instruction memory)

Used to read constants (`.rodata`) and to copy the `.data` section at start-up, with a fixed synchronous latency of 1 cycle. It serves the Boot memory and, with `MEM_INSTR_ON_BUS` false, the instruction memory:

| `core` top-level port | Direction | Stage | Meaning |
| :--- | :--- | :--- | :--- |
| `o_imem_addr2` | `out` (`addr_st`) | MEM | Byte address of the instruction memory read |
| `o_imem_rden2` | `out` | MEM | Read enable (`exmem_re_dmem and exmem_valid and is_imem_data`) |
| `i_imem_data2` | `in` | WB | 32-bit word returned in the next cycle |

### 3.2. Direct Data Memory (`[DATA_BASE, DATA_END)` with `MEM_DATA_ON_BUS` false)

Synchronous data memory with 1-cycle latency and writes controlled by a byte mask:

| `core` top-level port | Direction | Stage | Meaning |
| :--- | :--- | :--- | :--- |
| `o_dmem_addr` | `out` (`addr_st`) | MEM | Byte address of the access |
| `o_dmem_wdata` | `out` | MEM | 32-bit word with the write bytes positioned by the `store_manager` |
| `o_dmem_byteena` | `out` | MEM | 4-bit mask telling which bytes of `o_dmem_wdata` must be written |
| `o_dmem_en` | `out` | MEM | General enable of the direct data memory |
| `o_dmem_wren` | `out` | MEM | Write enable of the direct data memory |
| `o_dmem_rden` | `out` | MEM | Read enable of the direct data memory |
| `i_dmem_rdata` | `in` | WB | 32-bit word read from the direct data memory in the next cycle |

### 3.3. Variable-Latency External Port (Bus)

Every read or write that the two direct ports do not serve uses the external master port of the processor, which takes the instruction memory with `MEM_INSTR_ON_BUS`, the data memory with `MEM_DATA_ON_BUS` and every address outside the Boot memory and the instruction and data memories:

| `core` top-level port | Direction | Stage | Meaning |
| :--- | :--- | :--- | :--- |
| `o_ext_addr` | `out` (`addr_st`) | MEM | Byte address of the external access |
| `o_ext_wdata` | `out` | MEM | Aligned 32-bit write data |
| `o_ext_byteena` | `out` | MEM | Byte enable mask (4 bits) |
| `o_ext_rden` | `out` | MEM | Read request active while the valid access is in MEM |
| `o_ext_wren` | `out` | MEM | Write request active while the valid access is in MEM |
| `i_ext_rdata` | `in` | WB | 32-bit word returned by the external slave |
| `i_ext_ready` | `in` | MEM | Logic level that indicates completion of the external transaction (`'0'` holds the pipeline; default `'1'` when unconnected) |
| `i_ext_error` | `in` | MEM | Logic level raised together with `i_ext_ready` when no slave takes the address (default `'0'` when unconnected) |
| `o_mem_advance` | `out` | Global | Indicates to the external slave that the MEM stage advanced on the current clock edge (`base_run = '1'`) |
| `o_ext_is_mem` | `out` | MEM | The access falls in the instruction memory or the data memory on the bus, decided in EX and registered in EX/MEM |
| `o_ex_ea` | `out` (`addr_st`) | EX | Effective address of the access in EX, so a cache can read its RAMs one cycle earlier |
| `o_ext_cross` | `out` | MEM | The access in MEM crosses the word and uses two addresses |
| `o_ext_store` | `out` | MEM | The access in MEM is a store, without the trap gating |

External handshake protocol rules:

1. **Stability during wait:** while `sdram_access = '1'` and `i_ext_ready = '0'`, the `o_ext_wait` signal keeps `base_run = '0'`, freezing `reg_ex_mem` and keeping `o_ext_addr`, `o_ext_wdata`, `o_ext_byteena`, `o_ext_rden` and `o_ext_wren` stable.
2. **Level acknowledge (`i_ext_ready`):** the external slave must hold `i_ext_ready = '1'` until it observes `o_mem_advance = '1'`, ensuring the completion is not lost if the `multdiv` unit is also holding the pipeline in the same cycle.
3. **Read data preservation (`i_ext_rdata`):** the `i_ext_rdata` word stays stable until the WB cycle in which the load instruction is consumed by `stage_wb`.
4. **Branch flush inhibition during wait:** branches and jumps taken in the EX stage only flush `reg_if_id` and `reg_id_ex` when `pipe_run = '1'`, keeping the branch instruction in EX until the MEM access finishes.
5. **Error answer (`i_ext_error`):** the slave raises `i_ext_error = '1'` in the same cycle as `i_ext_ready = '1'` when no slave takes the address, and the transaction has no effect on the slave. The slave never raises `i_ext_error` without `i_ext_ready`, and the MEM stage decides the fault from `i_ext_error` alone, so the ready, which depends on the address, stays out of the exception path. With `PRIV_ACCESS_FAULTS`, the MEM stage raises in that cycle the load access fault (`mcause = 5`) or the store access fault (`mcause = 7`), with the effective address in `mtval` and the `mepc` of the instruction itself, through the same path as the address exception (`mem_trap_take`): the instruction in EX is discarded, the load writes no register and the `minstret` count does not include it. In a misaligned access that spans two words, the error of either word raises the fault of the access. Without `PRIV_ACCESS_FAULTS`, the error is ignored.

Contract K1 is this external port. In it, the prefix of the ports is `ext` (`o_ext_*` and `i_ext_*`) and the behaviour is that of the rules above, the same for any region behind it: an emulated backend (FPGA internal memory) or a device backend (the chip on the board). The core sees only the handshake, never what realises the region.

## 4. Sub-Word Alignment and Misalignment Exceptions

The data bus always operates on 32-bit words accompanied by `byteena`:

- **Naturally aligned accesses (`LB`/`LBU`/`SB` at any address, `LH`/`LHU`/`SH` at even addresses, `LW`/`SW` at multiples of 4):** on a store, `src/I-E/store_manager.vhd` replicates the byte or halfword across the byte lanes selected by `ea[1:0]` and asserts the corresponding bits of `o_byte_mask`; on a load, `src/I-E/extender_dmem.vhd` extracts the slice selected by `ea[1:0]` and applies sign or zero extension in the WB stage.
- **Misaligned accesses (`LW`/`SW` with `ea[1:0] /= "00"` or `LH`/`LHU`/`SH` with `ea[0] = '1'`):** with `ISA_ZICCLSM = true` (the Zicclsm extension), the hardware runs the access when it falls in the main memory, which is everything that is neither the Boot memory nor the direct instruction memory. An access that fits in one word (`LH`, `LHU` and `SH` with `ea[1:0] = "01"`) completes in one cycle, and an access that spans two words (`LW` and `SW` at offsets 1 to 3, `LH`, `LHU` and `SH` at offset 3) runs in two steps in the `misaligned_unit`. In step 1 the pipeline waits and the unit presents the word of the first byte, in step 2 it presents the next word, and the WB stage joins the two words of a load. An access that crosses the word is not atomic, because the first half may have been written when the second fails. The two words must lie in the same region, and an access outside the main memory or between regions is an access that the hardware does not run. With `ISA_ZICSR = true`, the instance of `src/Zicsr/trap_unit.vhd` in the MEM stage detects that access from the bits registered in EX/MEM, no memory access is issued, the instruction and the one in EX are discarded (`mem_trap_take`), and it raises a synchronous exception with `mcause = 4` (Load Address Misaligned) or `mcause = 6` (Store Address Misaligned), writing the effective address to `mtval`. With `ISA_ZICCLSM = false` every misaligned access is an access that the hardware does not run, and that combination requires `ISA_ZICSR = true`, otherwise elaboration fails.

## 5. Exceptions Without Zicsr

Without Zicsr the core has no CSRs to record an exception. The cause detector stays active, and an exception is signalled on outputs of the `core`, without redirecting the PC.

| Output | Meaning |
| :--- | :--- |
| `o_trap` | One-cycle pulse at `'1'` when an exception occurs |
| `o_trap_cause` | Cause code in the `mcause` format (2 illegal instruction, 3 `EBREAK`, 4 and 6 misaligned access that the hardware does not run, 11 `ECALL`) |
| `o_trap_pc` | PC of the instruction that raised the exception |
| `o_trap_take` | One-cycle pulse at `'1'` when the core takes an exception, with or without Zicsr (with Zicsr, `o_trap` stays at `'0'` and this pulse is the only external signal) |

The instruction that raised the exception is annulled in the EX stage, with no write to `rd` and no memory access, and the program goes on at the next instruction. Any CSR instruction is illegal without Zicsr, and a jump to a misaligned address is not checked. With Zicsr, `o_trap` stays at `'0'` and the other two outputs stay at zero. The environment around the core decides what to do with the signal.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
