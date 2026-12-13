# Core

🌐 [Português](README.md) · [English](README.en.md)

RISC-V RV32 processor in VHDL-2008 organized as an in-order 5-stage pipeline (IF, ID, EX, MEM, and WB), modularized by ISA extension (base `I` or `E`, and the extensions `M`, `Zmmul`, `Zicsr`, `Zicntr`, `Zihpm`, `Zifencei`, `Zicclsm`, `Zicond`, `Zimop`, `Zihintntl`, `Zihintpause`, and `Sscofpmf`) under a single top-level entity (`core`), accompanied by per-entity unit tests via cocotb/GHDL and formal verification via SymbiYosys.

## 1. Documentation

- [AUTHORS.en.md](AUTHORS.en.md): authors with commits in the repository, with name and GitHub account.
- [CONTRIBUTING.en.md](CONTRIBUTING.en.md): mandatory contribution rules, VHDL-2008 standard (`--std=08`), naming conventions, `i_`/`o_` port prefixes, file headers, docstrings, and documentation rules.
- [ISA/I/instructions.md](docs/en/ISA/I/instructions.md): RISC-V manual requirements for the RV32I base (programmer state, formats, the 37 instructions with encoding and semantics, `FENCE`, `ECALL`, `EBREAK`) and the Core behavior in each case.
- [ISA/I/description.md](docs/en/ISA/I/description.md): how the Core implements the RV32I base, with stages, control decoder, ALU, immediate and load extenders, store manager, forwarding and hazards.
- [ISA/I/construcao-incremental.md](docs/en/ISA/I/construcao-incremental.md): 32-bit RISC-V instruction formats and incremental datapath progression for the 37 base RV32I instructions.
- [ISA/I/ULA.md](docs/en/ISA/I/ULA.md): operation code, shared adder-subtractor, branches, shifters, and result selection of the ALU.
- [ARCHITECTURE.md](docs/en/pipeline/ARCHITECTURE.md): 5-stage pipeline microarchitecture, per-stage responsibilities, forwarding paths, load-use hazard detection, stall, flush, and support for the `M`, `Zicsr`, and `Zifencei` extensions.
- [TRACE.md](docs/en/pipeline/TRACE.md): retired instruction record in the RVFI format (the `o_trace` port and the `dbg_trace` generic), the layout of each field, the testbench file, the map to the `--log-commits` of Spike and what does not match it.
- [PIPELINE_ARCHITECTURE_GUIDE.md](docs/en/pipeline/PIPELINE_ARCHITECTURE_GUIDE.md): detailed reference of inter-stage interconnect signals, synchronous barriers (`IF/ID`, `ID/EX`, `EX/MEM`, `MEM/WB`), stall and flush equations, and branch resolution.
- [ISA/I/DECODER.md](docs/en/ISA/I/DECODER.md): decoding table of the base control unit, with the control signals of the 37 base RV32I instructions and the behavior of any other instruction as a `NOP`.
- [contracts/01-contrato-de-extensao.md](docs/en/contracts/01-contrato-de-extensao.md): extension directory contract, profile manifests (`profiles/*.yaml`), and single integration point for new extensions in the top-level entity.
- [contracts/02-barramento-e-memoria.md](docs/en/contracts/02-barramento-e-memoria.md): instruction and data bus protocol (memory map by region, byte addressing, byte enables, wait handshake for variable-latency memory, error answer of the external port, and instruction cache).
- [contracts/03-relogios-e-reset.md](docs/en/contracts/03-relogios-e-reset.md): contract K7, the clock roles (`core`, `fetch`, `mem`, `mem_pin`, `rst`), where the value of each one comes from and the reset latency.
- [contracts/04-contrato-de-boot.md](docs/en/contracts/04-contrato-de-boot.md): boot fragments by extension (`src/<Extension>/boot.inc`), the inclusion order, the state each one leaves and the verification in `tests/boot`.
- [ISA/Zicclsm/instructions.md](docs/en/ISA/Zicclsm/instructions.md) and [ISA/Zicclsm/description.md](docs/en/ISA/Zicclsm/description.md): what the profiles specification requires of Zicclsm and the hardware execution of misaligned loads and stores, access classification, regions covered in each memory map, and the two-step access that crosses a word.
- [FORMAL.md](docs/en/formal/FORMAL.md): formal proofs, solver engines, the result file of each engine and the rule of the aggregator that decides the `formal` CI check.
- [ISA/E/instructions.md](docs/en/ISA/E/instructions.md): what the manual requires of the RV32E base, which only reduces the integer registers to 16.
- [ISA/E/description.md](docs/en/ISA/E/description.md): the `RVE` constant that chooses the 32-register file (RV32I) or the 16-register file (RV32E), the illegal instruction with `x16` to `x31`, and the `ilp32e` ABI.
- [ISA/Zicsr/instructions.md](docs/en/ISA/Zicsr/instructions.md) and [ISA/Zicsr/description.md](docs/en/ISA/Zicsr/description.md): the Zicsr extension, with the instructions, encoding and read/write rules required by the manual, and the Core implementation (CSR file, synchronous exceptions, `MRET`, redirection and behavior without Zicsr).
- [ISA/Zicsr/boot.md](docs/en/ISA/Zicsr/boot.md): the Zicsr boot fragment, which leaves the machine state with no interrupt enabled or pending and with a safe trap handler.
- [ISA/Zicntr/instructions.md](docs/en/ISA/Zicntr/instructions.md) and [ISA/Zicntr/description.md](docs/en/ISA/Zicntr/description.md): the base counters `cycle`, `time` and `instret` (Zicntr), with what the manual requires, the 64-bit counter block, instruction retirement, the tick divider and `mcountinhibit`.
- [ISA/Zicntr/boot.md](docs/en/ISA/Zicntr/boot.md): the Zicntr boot fragment, which zeroes the machine counters and leaves them counting.
- [ISA/Zihpm/instructions.md](docs/en/ISA/Zihpm/instructions.md) and [ISA/Zihpm/description.md](docs/en/ISA/Zihpm/description.md): the `hpmcounter` performance counters (Zihpm), with what the manual requires, the organization of the event counters, the counting rule and the event table.
- [ISA/Zihpm/conformance.md](docs/en/ISA/Zihpm/conformance.md): each Zihpm requirement checked against the behavior of the Core, with the evidence of each line.
- [ISA/Zihpm/boot.md](docs/en/ISA/Zihpm/boot.md): the Zihpm boot fragment, which leaves the 29 event counters with no event selected and zeroed.
- [ISA/Sscofpmf/description.md](docs/en/ISA/Sscofpmf/description.md) and [ISA/Sscofpmf/conformance.md](docs/en/ISA/Sscofpmf/conformance.md): the Sscofpmf extension (count overflow and mode-based filtering) for a hart with machine mode only, and each requirement checked against the behavior of the Core.
- [ISA/Sscofpmf/boot.md](docs/en/ISA/Sscofpmf/boot.md): the Sscofpmf boot fragment, which clears the overflow state of the event counters.
- [profile/description.md](docs/en/profile/description.md): the files that define the profiles, the rules that generate the full matrix and the reference profiles of `profiles/`.
- [timing/P1_EXCECAO_DE_ACESSO_EM_MEM.md](docs/en/timing/P1_EXCECAO_DE_ACESSO_EM_MEM.md): the access exception decided in MEM.
- [timing/P2_DADO_DE_LOAD_REGISTRADO.md](docs/en/timing/P2_DADO_DE_LOAD_REGISTRADO.md): the load data registered at the end of WB.
- [timing/P3_ULA_DESLOCADOR_E_MULTIPLEXADOR.md](docs/en/timing/P3_ULA_DESLOCADOR_E_MULTIPLEXADOR.md): the shifter and the result multiplexer of the ALU.
- [timing/P4_CLASSIFICACAO_DO_ENDERECO_REGISTRADA.md](docs/en/timing/P4_CLASSIFICACAO_DO_ENDERECO_REGISTRADA.md): the classification of the effective address registered in EX/MEM.
- [timing/P5_BUSCA_E_CACHE_DE_INSTRUCOES.md](docs/en/timing/P5_BUSCA_E_CACHE_DE_INSTRUCOES.md): the fetch loop and the instruction cache.
- [timing/P6_LEITURA_REGISTRADA_DO_ZIHPM.md](docs/en/timing/P6_LEITURA_REGISTRADA_DO_ZIHPM.md): the registered read of the Zihpm bank.
- [timing/STALL_REGISTRADO_DO_MULTDIV.md](docs/en/timing/STALL_REGISTRADO_DO_MULTDIV.md): the multiplier and divider stall driven by a flip-flop, and its effect on the critical path.
- [timing/P7_FLUSH_SO_NOS_BITS_DE_CONTROLE.md](docs/en/timing/P7_FLUSH_SO_NOS_BITS_DE_CONTROLE.md): the barrier registers clear only the control bits on a discard.
- [timing/P8_ADIANTAMENTO_RESOLVIDO_EM_ID.md](docs/en/timing/P8_ADIANTAMENTO_RESOLVIDO_EM_ID.md): the forwarding selection resolved in ID, registered and replicated.
- [timing/P9_SEGUNDO_PATAMAR_DO_PERFIL_COMPLETO.md](docs/en/timing/P9_SEGUNDO_PATAMAR_DO_PERFIL_COMPLETO.md): the registered word crossing, the write of `mepc`, `mcause` and `mtval` one cycle after the trap, and the two-stage Zihpm read.
- [timing/P10_EXCECAO_DE_ENDERECO_E_PALAVRA_SEGUINTE_REGISTRADAS.md](docs/en/timing/P10_EXCECAO_DE_ENDERECO_E_PALAVRA_SEGUINTE_REGISTRADAS.md): the MEM address exception decided from bits registered in EX/MEM and the registered next word of the misaligned access.
- [timing/P10_ESCRITA_TARDIA_DOS_CONTADORES.md](docs/en/timing/P10_ESCRITA_TARDIA_DOS_CONTADORES.md): the CSR counter writes with a late gate of their own, outside the general decoder.
- [timing/P11_CLASSIFICACAO_DO_BARRAMENTO_REGISTRADA_E_ENDERECO_DO_SOMADOR.md](docs/en/timing/P11_CLASSIFICACAO_DO_BARRAMENTO_REGISTRADA_E_ENDERECO_DO_SOMADOR.md): the classification of the access as a bus memory registered in EX/MEM and the effective address taken straight from the ALU adder.
- [timing/P12_DECISAO_TARDIA_DO_PC_E_CONTROLES_DECODIFICADOS_EM_REGISTRADOR.md](docs/en/timing/P12_DECISAO_TARDIA_DO_PC_E_CONTROLES_DECODIFICADOS_EM_REGISTRADOR.md): the branch decision entering only the final PC selector, the MEM/WB shift decoded in a register, the registered load of the dependency check and the exception without branch for the CSR writes.
- [timing/P13_DESVIO_REGISTRADO_COMPARADOR_PROPRIO_E_LEITURA_REGISTRADA_DE_CSR.md](docs/en/timing/P13_DESVIO_REGISTRADO_COMPARADOR_PROPRIO_E_LEITURA_REGISTRADA_DE_CSR.md): the branch applied from a register, its own branch comparator, the registered read of every CSR and the ALU result in the last selector.
- [ISA/M/instructions.md](docs/en/ISA/M/instructions.md): instructions of the `M` extension according to the RISC-V manual (chapter 11), with encoding, division, division by zero and overflow.
- [ISA/M/description.md](docs/en/ISA/M/description.md): how the Core executes `M`, with the decoder, the non-restoring divider, the pipeline stall, pair fusion and formal verification.
- [ISA/Zmmul/instructions.md](docs/en/ISA/Zmmul/instructions.md): instructions of the `Zmmul` extension (multiplication only, section 11.1.3 of the manual), with encoding and semantics.
- [ISA/Zmmul/description.md](docs/en/ISA/Zmmul/description.md): how the Core executes `Zmmul`, with the configuration, decoding without division and the multiplier (DSP blocks by default, radix-2 Booth as the alternative).
- [ISA/Zicond/instructions.md](docs/en/ISA/Zicond/instructions.md) and [ISA/Zicond/description.md](docs/en/ISA/Zicond/description.md): `Zicond` extension (`czero.eqz` and `czero.nez`, chapter 10 of the manual), encoding, semantics and the execution in the Core.
- [ISA/Zifencei/instructions.md](docs/en/ISA/Zifencei/instructions.md) and [ISA/Zifencei/description.md](docs/en/ISA/Zifencei/description.md): the Zifencei extension (`FENCE.I`), manual requirements, regions that go through the instruction cache, execution with and without a write-back data cache, effect on the pipeline and the caches, and cost. The boot fragment is in [ISA/Zifencei/boot.md](docs/en/ISA/Zifencei/boot.md).
- [ISA/Zimop/instructions.md](docs/en/ISA/Zimop/instructions.md) and [ISA/Zimop/description.md](docs/en/ISA/Zimop/description.md): the Zimop extension (`mop.r.n` and `mop.rr.n`), manual requirements, encoding of the 40 instructions, decoding in the ID stage and verification.
- [ISA/Zihintntl/instructions.md](docs/en/ISA/Zihintntl/instructions.md) and [ISA/Zihintntl/description.md](docs/en/ISA/Zihintntl/description.md): the Zihintntl extension (`ntl.p1`, `ntl.pall`, `ntl.s1` and `ntl.all`), hint encodings and execution as `nop`.
- [ISA/Zihintpause/instructions.md](docs/en/ISA/Zihintpause/instructions.md) and [ISA/Zihintpause/description.md](docs/en/ISA/Zihintpause/description.md): the Zihintpause extension (`pause`), hint encoding and execution as `nop`.
- [MEMORY_WIDTH.md](docs/en/pipeline/MEMORY_WIDTH.md): rules for the adapter between the Core's 32-bit word and a narrower or wider memory, covering address, byte mask, read, ready signal and interaction with misaligned access.
- [bugs/DIVISOR_SEM_SINAL_ACIMA_DE_2_31.md](docs/en/bugs/DIVISOR_SEM_SINAL_ACIMA_DE_2_31.md): mathematical analysis of the partial remainder range in non-restoring division and the use of 34 internal bits for unsigned divisors above $2^{31}$.
- [bugs/FLUSH_COM_PIPELINE_PARADO.md](docs/en/bugs/FLUSH_COM_PIPELINE_PARADO.md): analysis of the interaction between branch redirection in EX and global pipeline stall caused by memory wait in MEM.
- [bugs/LOAD_EM_WB_DURANTE_STALL.md](docs/en/bugs/LOAD_EM_WB_DURANTE_STALL.md): analysis of a load held in WB that was overwritten by the next load while the M unit stalls the pipeline.

## 2. Repository Structure

| Path | Contents |
| :--- | :--- |
| `src/common/` | Submodule [Common-Components](https://github.com/insper-riscv/Common-Components): the `config_pkg` and `utils_pkg` packages and the generic blocks (adder, flip-flop, registers, 64-bit counter, multiplexers and one-hot decoder) the Core imports |
| `src/shared/` | Core parts used by every profile: type and constant packages, inter-stage barrier registers, base control unit, register file, forwarding and hazard units and PC generator |
| `src/I-E/` | Blocks shared by the RV32I and RV32E bases (the RV32E only cuts the register file to 16), comprising the ALU, immediate extender, memory read extender, and store alignment manager |
| `src/M/` | Integer multiplication and division extension RV32M, containing a dedicated decoder, a multiplier in DSP blocks (default) or sequential radix-2 Booth, 34-bit non-restoring divider, pair fusion record, and integration unit |
| `src/Zicsr/` | Machine-mode Control and Status Registers (CSRs) extension and synchronous exception and trap-return (`MRET`) detection unit |
| `src/Zihpm/` | Extension of the `hpmcounter3` to `hpmcounter31` event counters, with the counter bank and the table of core events |
| `src/Zicntr/` | Counters extension: `mcycle`, `minstret`, `time` and the mirrors `cycle`, `instret`, `time`, with the 64-bit counter and the time divider |
| `src/Zicclsm/` | Unit for misaligned access to the main memory (`misaligned_unit`), which splits an access that crosses a word into two steps |
| `src/Zifencei/` | Instruction-memory synchronization extension (`FENCE.I`), with optional write-back data-cache flush handshake support |
| `src/Zicond/` | Conditional zero extension (`czero.eqz` and `czero.nez`), with a decoder in the ID stage and an execution unit in the EX stage |
| `src/Zimop/` | May-Be-Operations extension (`mop.r.n` and `mop.rr.n`), which write zero to `rd` |
| `src/Zihintntl/` | Non-temporal locality hint extension (`ntl.p1`, `ntl.pall`, `ntl.s1` and `ntl.all`), which execute as `nop` |
| `src/Zihintpause/` | Extension of the `pause` hint, which executes as `nop` |
| `src/Sscofpmf/` | Boot fragment of the Sscofpmf extension (event counter overflow); its logic lives in `csr_file` and in the Zihpm counter bank, and it needs Zihpm and the machine interrupts |
| `src/core/` | Entities for the 5 pipeline stages (`stage_if`, `stage_id`, `stage_ex`, `stage_mem`, `stage_wb`) and the processor structural top level (`core`) |
| `src/trace/` | Package `trace_pkg` with the `trace_t` type of the retired instruction record (RVFI), on the `o_trace` port of `core`, the entity `trace_pipe`, which carries the instruction data to WB, and `trace_retire`, which assembles the record ([documentation](docs/en/pipeline/TRACE.md)) |
| `profiles/` | The profile specification (`matrix.yaml`) and the source manifests of the profiles that prove the core builds without the optional directories (`rv32i.yaml`, `rv32i_zmmul.yaml`, `rv32im.yaml`, `rv32im_zicsr.yaml`, `rv32im_zicsr_irq.yaml`, `rv32im_zicond.yaml`, `rv32im_zimop.yaml`, `rv32im_zicsr_zifencei.yaml`, `rv32im_zicclsm_zicntr_zifencei.yaml`, `rv32im_zicclsm_zicntr_zihpm_zifencei.yaml`, `rv32im_zicclsm_zicntr_zihpm_zifencei_reduced.yaml`) in dependency order |
| `formal/` | SystemVerilog properties (`*_props.sv`), the variants of `config_pkg` (`configs.yaml`), the formal verification script via GHDL + Yosys + SymbiYosys (`run.py`) and the aggregator of the engines (`aggregate.py`) ([documentation](docs/en/formal/FORMAL.md)) |
| `tests/python/` | Per-entity and top-level integration unit tests in cocotb/GHDL ([documentation](tests/python/README.en.md)) |
| `tests/boot/` | Boot fragment verification: assembly of every macro combination and the run on Spike ([contract](docs/en/contracts/04-contrato-de-boot.md)) |

## 3. ISA Profiles

The structural top level `core` reads one boolean constant per extension from the `config_pkg` (Common-Components), which enables or disables the extension at elaboration time. The top level of a platform compiles the `config_pkg` generated from `platform.yaml` in the place of the default package (RV32I with Zicclsm), and the tests and the formal proofs swap the file for a variant of `formal/configs.yaml`:

| Extension | Constant | Default | With the constant false |
| :--- | :--- | :--- | :--- |
| M | `ISA_M` | `false` | M instructions are illegal (cause 2 with Zicsr, `o_trap` without Zicsr) |
| Zmmul | `ISA_ZMMUL` | `false` | Multiplication instructions are illegal (cause 2 with Zicsr, `o_trap` without Zicsr) |
| Zicsr | `ISA_ZICSR` | `false` | No CSRs and no traps; the core signals the exception on `o_trap` |
| Zicntr | `ISA_ZICNTR` | `false` | No `cycle`, `time` and `instret` counters; requires Zicsr |
| Zihpm | `ISA_ZIHPM` | `false` | No `hpmcounter3` to `hpmcounter31` event counters; requires Zicsr, and `hpm_counters` and `hpm_width` size the bank |
| Zifencei | `ISA_ZIFENCEI` | `false` | `FENCE.I` is illegal (cause 2 with Zicsr, `o_trap` without Zicsr) |
| Zimop | `ISA_ZIMOP` | `false` | The 40 encodings of `mop.r.n` and `mop.rr.n` are illegal (cause 2 with Zicsr, `o_trap` without Zicsr) |
| Zihintntl | `ISA_ZIHINTNTL` | `false` | The four `ntl.*` hints remain an `ADD` to `x0`, which is also a `nop` |
| Zihintpause | `ISA_ZIHINTPAUSE` | `false` | `pause` remains a `FENCE`, which is also a `nop` |
| Zicclsm | `ISA_ZICCLSM` | `true` | Every misaligned access traps |
| Zicond | `ISA_ZICOND` | `false` | `czero.eqz` and `czero.nez` are illegal (cause 2 with Zicsr, `o_trap` without Zicsr) |
| Sscofpmf | `ISA_SSCOFPMF` | `false` | No count overflow; requires Zihpm and the machine interrupts |
| Machine interrupts | `PRIV_M_INTERRUPTS` | `false` | `mip` and `mie` are inert and `mtvec` has no vectored mode; requires Zicsr |
| Access faults | `PRIV_ACCESS_FAULTS` | `false` | No access faults (causes 1, 5 and 7) outside the valid map; requires Zicsr |

The constants of the memory system and of the base also come from the `config_pkg`, and the generics of `core` set how it is built:

| Name | Default | Meaning |
| :--- | :--- | :--- |
| `RVE` | `false` | RV32E base (16 registers) when true, RV32I (32) when false |
| `MEM_L1I` | `false` | There is an instruction cache; requires `FLASH_ON_BUS` |
| `FLASH_ON_BUS` | `false` | The FLASH is reached through the bus when true, through the direct port of the core when false |
| `RAM_ON_BUS` | `false` | The RAM is reached through the bus when true, through the direct port of the core when false |
| `MEM_L1D` | `false` | There is a data cache; requires `RAM_ON_BUS` |
| `time_external` | `false` | The `time` CSR mirrors the `i_mtime` port of the platform (CLINT) instead of the own counter |
| `tick_cycles` | `50` | Core clock cycles per tick of the `time` counter |
| `hpm_counters` | `29` | Number of real event counters of Zihpm, the others read zero |
| `hpm_width` | `64` | Width in bits of each real event counter, from 0 to 64 |
| `early_addr` | `false` | The instruction memories read the address one cycle ahead (`o_if_addr_nx`) |
| `dbg_trace` | `false` | Turns on the retired instruction record on the `o_trace` port ([TRACE.md](docs/en/pipeline/TRACE.md)) |

A profile is a combination of those extensions, and two rules define the valid combinations: a profile name never carries M and Zmmul together, because M already includes the multiplication of Zmmul and turns the `ISA_ZMMUL` constant on, and Zicntr and Zihpm imply Zicsr, because the counters are CSRs. A core with neither Zicsr nor Zicclsm is also valid: the misaligned access is only signalled on `o_trap`. The base is RV32I (`RVE` false) or RV32E (`RVE` true, see [ISA/E/description.md](docs/en/ISA/E/description.md)), and each base accepts all 240 combinations of extensions, which gives 480 profiles. The list of profiles comes from `profiles/matrix.yaml`, which expands Zimop and Zicond like the others and leaves out Zihintntl, Zihintpause, Sscofpmf, the machine interrupts and the access faults; the `rv32im_zicond` and `rv32im_zimop` reference profiles turn each one on alone in the GHDL build:

```bash
riscv-tools profiles --spec profiles/matrix.yaml                    # one name per line
riscv-tools profiles --spec profiles/matrix.yaml --format generics  # name and constants (-gisa_x=value and -grve=value, which the Makefile turns into ISA_X and RVE)
make profile-matrix                                                        # elaborate each profile with its config_pkg
```

When an extension is disabled by its constant, the corresponding instructions are illegal: with Zicsr they raise cause 2 of `mcause`, and without Zicsr they pulse `o_trap`, and in both cases they write no register and access no memory.

## 4. Verification and Execution

### 4.1. Local execution

```bash
git clone --recurse-submodules https://github.com/insper-riscv/Core.git
cd Core
uv sync

make check          # VHDL syntax check of all sources in topological order
make profiles       # Independent compilation and elaboration of each profile in profiles/*.yaml
make test           # Run the full cocotb test suite (or make test TEST=ALU for a single target)
make paths          # Validate that all file paths listed in the manifests exist
make configs        # Generate the config_pkg of each variant of formal/configs.yaml in build/configs/
make check-rv64     # Analyze the sources with the RV64 config_pkg
make test-boot      # Assemble the boot fragments and run them on Spike (needs the ci-elf image)
make formal         # Run formal proofs (SymbiYosys) with the engine of FORMAL_ENGINE (bitwuzla by default)
```

The `check`, `check-rv64`, `profiles` and `paths` targets call `riscv-tools`, which `uv sync` does not install. It comes in the image of section 4.2 and is published by [insper-riscv/Tools](https://github.com/insper-riscv/Tools).

### 4.2. Execution via Docker

The `ghcr.io/insper-riscv/ci-vhdl:latest` image published by [insper-riscv/Infra](https://github.com/insper-riscv/Infra) includes GHDL (LLVM backend), Yosys, SymbiYosys, the Yices and Bitwuzla solvers, `uv`, Python 3.14, and cocotb 2.1.0 pre-installed:

```bash
docker run --rm -v "$PWD:/workspace" -w /workspace ghcr.io/insper-riscv/ci-vhdl:latest \
  bash -c "uv sync && make check && make profiles && make test && make formal"
```

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](LICENSE).
