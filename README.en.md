# Core

🌐 [Português](README.md) · [English](README.en.md)

Core is the processor of the [Insper RISC-V](https://github.com/insper-riscv) project, a 32-bit RISC-V core in VHDL-2008 with an in-order five-stage pipeline. Each extension of the instruction set (ISA) can be turned on or off for synthesis and simulation.

This repository holds the core and its tests. Memories and peripherals are separate modules. [Insper-RISC-V](https://github.com/insper-riscv/Insper-RISC-V) puts them together into a complete platform.

| Target | How the core is used today |
| :--- | :--- |
| Simulation | The tests of this repository, with GHDL and cocotb |
| FPGA | In the board platforms of Insper-RISC-V |
| ASIC | In the Insper-RISC-V design without a process library |

## 1. What the core implements

An **extension** adds instructions or features to the ISA base. A **CSR** is a control and status register. A **trap** is the jump to a handler, caused by an exception or an interrupt.

| Part | What exists |
| :--- | :--- |
| Base | RV32I, with 32 registers, or RV32E, with 16 |
| Multiplication and division | M, or Zmmul for multiplication only |
| CSRs and exceptions | Zicsr, in machine mode and, with U, in user mode |
| Counters | Zicntr (cycles, time and instructions), Zihpm (events) and Sscofpmf (counter overflow) |
| Memory | Zicclsm (misaligned access), Zifencei (`FENCE.I`), Zilsd and Zclsd (load and store pairs) |
| Conditional and reserved | Zicond and Zimop |
| Bit manipulation | Zba, Zbb and Zbs (the B extension), Zbc, Zbkb, Zbkc and Zbkx |
| Hints | Zihintntl and Zihintpause |
| 16-bit instructions | Zca (the C extension), Zcb, Zcmop and Zcmp |
| Privileged features | Software, timer and external interrupts, access faults for addresses outside the map, physical memory protection (Smpmp and Smepmp), non-maskable interrupt (Smrnmi), debug mode (Sdext) and debug triggers (Sdtrig) |

## 2. Pipeline

After reset, the core fetches the first instruction from address 0, in the boot memory. The memories sit outside the core, connected to its ports.

```mermaid
flowchart LR
    BOOT[(Boot memory)] --> IF
    IMEM[(Instruction memory)] --> IF
    IF["IF<br>fetch"] --> ID["ID<br>decode"] --> EX["EX<br>execute"] --> MEM["MEM<br>access"] --> WB["WB<br>complete"]
    MEM <--> DMEM[(Data memory)]
    MEM <--> EXT[(External bus)]
    IMEM --> MEM
    EX -. branch or trap .-> IF
    MEM -. access exception .-> IF
    MEM -. forwarding .-> EX
    WB -. forwarding .-> EX
    WB -. register write .-> ID
```

| Stage | What it does |
| :--- | :--- |
| IF | Picks the next address and fetches the instruction |
| ID | Decodes, reads the registers and detects dependencies |
| EX | Runs the ALU, resolves branches, multiplies, divides and handles CSRs |
| MEM | Reads or writes the data memory or the external bus |
| WB | Adjusts the loaded data and picks the value of the destination register |

| Situation | Behavior |
| :--- | :--- |
| Result still in the pipeline | It is forwarded to EX |
| Use of the data of a load | The pipeline waits up to two cycles |
| Taken branch or jump | It is resolved in EX, and the wrong-path instructions are discarded |
| Multiplication, division, CSR or slow memory | The pipeline waits for the result |

## 3. Configuration

The configuration has two parts. The `config_pkg` package sets **which ISA** the software sees. The generics of the `core` entity set **how** the core is built.

### 3.1. ISA

The `config_pkg` comes from [Common-Components](https://github.com/insper-riscv/Common-Components), in `src/common/`. Unchanged, it describes an RV32I with Zicclsm.

Each extension has an `ISA_*` constant. The E base is `RVE` and the privileged features are `PRIV_*`. The memory map and the caches are there too.

The instructions of a disabled extension are illegal. Without Zicsr, the core only signals the exception on the `o_trap` output.

| To turn on | You must turn on |
| :--- | :--- |
| M | Zmmul |
| Zicntr, Zihpm, interrupts or access faults | Zicsr |
| Sscofpmf | Zihpm and interrupts |
| Instruction or data cache | Bus access to the matching memory |

A combination that breaks these rules stops elaboration with a message.

In a **platform** (core, memories and peripherals described in a `platform.yaml`), [`riscv-tools`](https://github.com/insper-riscv/Tools) generates the package from this block.

```yaml
core:
  type: 32
  base: I
  extensions:
    - M
    - Zicclsm
    - Zicntr
```

Outside a platform, a script of this repository writes a copy of the package with the constants changed. Compile that copy in place of the original.

```bash
bash formal/config_variant.sh --set "ISA_M=true ISA_ZMMUL=true" build/config_pkg.vhd
```

### 3.2. Generics

| Generic | Default | What it sets |
| :--- | :--- | :--- |
| `time_external` | `false` | The `time` CSR copies the time received from the platform on `i_mtime` |
| `tick_cycles` | `50` | Clock cycles per increment of the internal time counter |
| `hpm_counters` | `29` | Number of implemented event counters |
| `hpm_width` | `64` | Width in bits of each event counter |
| `early_fetch_addr` | `false` | Sends the fetch address one cycle early to the instruction memories |
| `rvfi_trace` | `false` | Publishes each completed instruction on `o_trace`, in the RVFI (RISC-V Formal Interface) format |
| `nmi_vector` | `4` | Address of the non-maskable interrupt handler (Smrnmi), aligned to 4 bytes |
| `nmi_exc_vector` | `8` | Address of the handler of exceptions taken with `mnstatus.NMIE` at zero (Smrnmi), aligned to 4 bytes |

## 4. Use it in a design

For a ready SoC, with memories, peripherals and boards, start with [Insper-RISC-V](https://github.com/insper-riscv/Insper-RISC-V). To use only the core in your VHDL, follow the steps below.

1. Add Core to your repository as a submodule. Its own submodule, `src/common/`, must come along.

   ```bash
   git submodule add https://github.com/insper-riscv/Core.git
   git submodule update --init --recursive
   ```

2. List the VHDL files in compilation order.

   ```bash
   riscv-tools --root Core sources core
   ```

3. If you need another ISA, replace the `config_pkg` of the list with yours (section 3.1).
4. Instantiate the `core` entity, from [`src/core/core.vhd`](src/core/core.vhd), and connect its ports.

| Port group | What it connects |
| :--- | :--- |
| Clock and reset | One clock and one active-high reset |
| Instructions | Fetch address and words from the boot and instruction memories |
| Data | Data memory, with byte writes |
| External bus | All other addresses, with wait and error signals |
| Cache | Fetch, invalidation and flush of the external caches |
| Interrupts and time | Software, timer and external lines, and the platform time |
| Observation | Exceptions, completed instructions and events for the counters |

## 5. Test

The tools come ready in the `ci-vhdl` image, the same one used by continuous integration.

```bash
git clone --recurse-submodules https://github.com/insper-riscv/Core.git
cd Core
docker run --rm -it -v "$PWD:/workspace" -w /workspace ghcr.io/insper-riscv/ci-vhdl:latest bash
```

Inside the container, run the targets.

```bash
uv sync             # Python dependencies of the tests
make check          # analysis of all the VHDL
make test           # cocotb tests
make test TEST=ALU  # a single test
make profiles       # elaboration of several extension combinations
make formal         # formal proofs with SymbiYosys
make paths          # listed files and repository layout
```

The `make test-boot` target runs the startup code of each extension on the Spike simulator. It uses the `ci-elf` image, which holds the RISC-V compiler.

## 6. Folder layout

| Folder | Contents |
| :--- | :--- |
| `src/core/` | The top entity and the five stages |
| `src/shared/` | Pipeline registers, register file, control and forwarding |
| `src/I-E/` | ALU and the other blocks of the I and E bases |
| `src/M/`, `src/Zicsr/` and the others named after an extension | The VHDL or the startup code of that extension |
| `src/trace/` | Record of the completed instructions |
| `src/common/` | Submodule with the generic blocks and the `config_pkg` |
| `profiles/` | Base and extension combinations used in verification |
| `formal/` | Properties and scripts of the formal proofs |
| `tests/` | cocotb tests and startup code tests |
| `docs/` | Documentation in Portuguese and English |

## 7. Where to start

| I want to | Read |
| :--- | :--- |
| Understand the pipeline | [Architecture](docs/en/pipeline/ARCHITECTURE.md) |
| Connect memories to the core | [Bus contract](docs/en/contracts/02-barramento-e-memoria.md) |
| Create an extension | [Extension contract](docs/en/contracts/01-contrato-de-extensao.md) |
| Contribute | [CONTRIBUTING.en.md](CONTRIBUTING.en.md) |
| See every document | [Documentation index](docs/en/README.md) |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](LICENSE).
