# Contribution Guide

🌐 [Português](CONTRIBUTING.md) · [English](CONTRIBUTING.en.md)

This document gathers the rules of the `Core` repository: VHDL synthesis compatibility, design for reuse, and verification before the pull request. The per-language coding rules are in the organization guides (section 2).

## 1. VHDL-2008 Standard and Synthesis Compatibility

All hardware code in the project is written and validated under the **IEEE 1076-2008 (VHDL-2008)** standard, compiled in GHDL with the `--std=08` flag, and synthesized in Quartus Prime.

| Rule | Specification |
| :--- | :--- |
| Language standard | VHDL-2008 (`--std=08`) across all `.vhd` files |
| Permitted IEEE packages | Only `ieee.std_logic_1164.all` and `ieee.numeric_std.all` |
| Prohibited packages | `std_logic_arith`, `std_logic_unsigned`, and `std_logic_signed` must never be used |
| Module instantiation | Direct entity instantiation (`inst_name : entity work.entity_name`) for all project code, without exception and without a `component` declaration. The only exception is the narrow list of vendor primitives with no entity visible to VHDL, defined in `vendor_primitives.yaml` of `riscv-tools`; `altsyncram` and `sld_virtual_jtag` (they require `library altera_mf;`) and `sdram_platform_pll` (no library) use `component`, because Quartus Lite 25.1 rejects direct instantiation of them (error 10481). A generated and documented PLL goes in `tree.vhdl_style.exclude` of `paths.yaml` |
| Port mapping (`port map`) | Always associate by name (`i_port => signal`) and use intermediate signals for logical expressions or dynamic slices, because GHDL requires globally static expressions in port map actuals |
| Latch prevention | Every signal assigned in a combinational process or conditional assignment must receive an explicit default value across all branches (`else` / `when others =>`) |
| Configuration asserts | Every dependency between the extension and memory map constants lives in the `check_config` function of the `config_pkg`, called once in the `generate` of the `core` (`if check_config generate`), and every entity generic range has an `assert ... severity failure` at the top of the entity; the message always carries the constant or generic name and the cause (`Zicntr and Zihpm require Zicsr`) |

The reference standard is [IEEE Std 1076-2008, IEEE Standard VHDL Language Reference Manual](https://standards.ieee.org/ieee/1076/3666/). In academic work, cite it with the BibTeX entry below:

```bibtex
@misc{ieee1076,
  title        = {IEEE Standard VHDL Language Reference Manual},
  author       = {{IEEE}},
  year         = {2008},
  note         = {IEEE Std 1076-2008},
  howpublished = {\url{https://standards.ieee.org/ieee/1076/3666/}}
}
```

The organization into reusable blocks with explicit interfaces and parameters follows [IEEE Std 1685, IEEE Standard for IP-XACT](https://standards.ieee.org/ieee/1685/10583/), whose BibTeX entry is:

```bibtex
@misc{ieee1685,
  title        = {IEEE Standard for IP-XACT, Standard Structure for Packaging, Integrating, and Reusing IP within Tool Flows},
  author       = {{IEEE}},
  year         = {2022},
  note         = {IEEE Std 1685-2022},
  howpublished = {\url{https://standards.ieee.org/ieee/1685/10583/}}
}
```

The design-for-reuse methodology for hardware blocks follows the book *Reuse Methodology Manual for System-on-a-Chip Designs* (3rd edition, Springer, 2002) by Keating and Bricaud, a copyrighted work available only by purchase or through an institutional library:

```bibtex
@book{keating2002rmm,
  title     = {Reuse Methodology Manual for System-on-a-Chip Designs},
  author    = {Keating, Michael and Bricaud, Pierre},
  edition   = {3},
  year      = {2002},
  publisher = {Springer},
  isbn      = {978-1402071416}
}
```

## 2. Organization Guides

The per-language coding rules apply to every repository of the organization and live in the [contribution guides](https://github.com/insper-riscv/.github/tree/main/contributing). This repository uses the guides below and adds only the rules that are specific to it, in the other sections.

| Language | Guide |
| :--- | :--- |
| VHDL | [vhdl.md](https://github.com/insper-riscv/.github/blob/main/contributing/en/vhdl.md) |
| C | [c.md](https://github.com/insper-riscv/.github/blob/main/contributing/en/c.md) |
| Python | [python.md](https://github.com/insper-riscv/.github/blob/main/contributing/en/python.md) |
| Bash | [bash.md](https://github.com/insper-riscv/.github/blob/main/contributing/en/bash.md) |
| Markdown | [markdown.md](https://github.com/insper-riscv/.github/blob/main/contributing/en/markdown.md) |

## 3. Mandatory VHDL Naming and Port Prefixes

All code identifiers must be written in **English**, whereas all comments and file headers must be written in **Portuguese**.

| VHDL Element | Convention | Examples |
| :--- | :--- | :--- |
| Entities, architectures, and packages | `snake_case` (except the structural top level `core`) | `stage_ex`, `control_unit`, `alu_consts`, `rtl` |
| Input ports (`in`) | Mandatory `i_` prefix + `snake_case` | `i_clk`, `i_rst`, `i_rs1_val`, `i_pipe_run` |
| Output ports (`out`) | Mandatory `o_` prefix + `snake_case` | `o_alu_out`, `o_we_reg`, `o_stall`, `o_wb_data` |
| Generics | Descriptive `snake_case` | `data_width`, `addr_width`, `tick_cycles`, `hpm_width` |
| Constants (`constant`) | `UPPER_SNAKE_CASE` | `WORD_WIDTH`, `ALU_ADD`, `OPCODE_JALR`, `REG_ZERO` |
| Types (`type`) | `snake_case` with `_t` suffix | `word_array_t`, `ctrl_bus_t` |
| Subtypes (`subtype`) | `snake_case` with `_st` suffix | `word_st`, `alu_op_st` |
| Internal signals and variables | `snake_case` (prefixed by the stage name where applicable) | `ex_alu_result`, `id_imm`, `wb_ram_raw` |
| Instance labels | `inst_` prefix + `snake_case` | `inst_alu`, `inst_reg_file`, `inst_pc_reg` |
| Generate labels | `gen_` prefix + `snake_case` | `gen_has_m`, `gen_lanes` |
| Process labels | `proc_` prefix + `snake_case`, mandatory on every process and repeated on `end process` | `proc_regs`, `proc_next_state`, `proc_sync_done` |

## 4. VHDL File Headers and Docstrings

### 4.1. Mandatory File Header

Every `.vhd` file must begin with a header block (`-- ====...====`) in Portuguese describing the architectural responsibility of the package or entity. No VHDL line is longer than 120 characters (the VSG default), no file exceeds 2000 lines and no process exceeds 500:

```vhdl
-- ============================================================================
-- <Short title of the package or entity>
-- ============================================================================
-- <Clear description in Portuguese of the module's role in the processor,
--  primary interfaces, cycle/latency invariants, or parameters.>
-- ============================================================================
```

Internal sections within an architecture must use single-hyphen dividers (`-- ----...----`).

### 4.2. Individual Docstring Above Every Declaration

Every individual `generic`, `port`, `constant`, `subtype`, `type`, `signal`, `alias`, and `variable` declaration must have its own descriptive comment in Portuguese on the line immediately above it. End-of-line inline comments do not replace the docstring above the declaration:

```vhdl
entity mux_2x1 is
    generic(
        -- Largura em bits dos barramentos de entrada e saída
        data_width : natural := 32
    );
    port(
        -- Entrada selecionada quando i_sel vale '0'
        i_d0  : in  std_logic_vector(data_width - 1 downto 0);
        -- Entrada selecionada quando i_sel vale '1'
        i_d1  : in  std_logic_vector(data_width - 1 downto 0);
        -- Bit seletor entre i_d0 ('0') e i_d1 ('1')
        i_sel : in  std_logic;
        -- Saída multiplexada resultante
        o_out : out std_logic_vector(data_width - 1 downto 0)
    );
end entity mux_2x1;
```

## 5. Design for Reuse and Zero Duplication

The project follows the *Design for Reuse* practice described in the *Reuse Methodology Manual* (Keating and Bricaud). Each rule below translates into a criterion that can be checked in review:

| # | Rule | Review criterion |
| :--- | :--- | :--- |
| 1 | **Single-purpose blocks:** separate control, datapath, and protocol interface into distinct entities | An entity with more than one job must be split; a structural top level only connects instances |
| 2 | **Parameterization through `generic` and package constants:** no width, depth, or feature fixed inside the architecture | No magic literal in the logic; codes, addresses, and selectors live in constant packages |
| 3 | **Standardized, interchangeable interfaces:** entities with the same port signature can be swapped without changing whoever instantiates them | Changing a block's architecture must not change its ports or its externally observable behavior |
| 4 | **Lean ports:** the entity exposes only the ports and generics it uses | Signals or generics "for future use" do not belong in an entity |
| 5 | **Dependence on ports only:** the upper level knows the entity declaration, never the internals of its architecture | The top level never carries fine-grained implementation logic |
| 6 | **Composition with already verified leaf blocks:** reuse existing primitives | Do not reimplement with ad-hoc processes or operators what a primitive or an already computed signal provides |
| 7 | **Extensions as optional blocks:** each extension lives in its own directory, enabled by a boolean constant of the `config_pkg` on the `core` top level, and, when disabled, generates no logic and its instructions write no register and no memory | Contract in [docs/en/contracts/01-contrato-de-extensao.md](docs/en/contracts/01-contrato-de-extensao.md); the top level `src/core/core.vhd` connects the five stages and the four barrier registers and also carries the global stall, flush and redirect coordination, the PMP wait and the debug multiplexing, which is control logic to move into entities of their own |

## 6. Mandatory Verification Before Opening a Pull Request

Any change to code, configuration, or documentation must pass the commands below without errors before submission:

```bash
make check     # Check the VHDL-2008 syntax of all sources in topological order
riscv-tools --root . check-vhdl-style  # Headers, ports, docstrings and naming, as in the VHDL: Syntax job
make profiles  # Compile and elaborate every profile in profiles/*.yaml under GHDL
make test      # Run the per-entity tests (cocotb + GHDL)
make paths     # Verify the paths of paths.yaml and the repository tree (riscv-tools check-tree)
make test-boot # Assemble the boot fragments in every combination and run them on Spike (toolchain and Spike of the ci-elf image)
make test-priv # Compares the core with Spike: privilege, PMP, pairs, triggers, Zcmp, Zcmt, and Sscofpmf
make formal    # Run the formal proofs (SymbiYosys) with the engine of FORMAL_ENGINE (bitwuzla by default)
```

The CI runs the proofs once per engine, in the jobs (`VHDL: Formal (yices)`, `VHDL: Formal (bitwuzla)`, and `VHDL: Formal (abc-bmc3)`) and the aggregator job `VHDL: Formal` decides from the results: every proof must have an answer, and the engines that answered must agree with each other and with the expected result. The name `VHDL: Formal` is the check the default-branch ruleset requires, so renaming it requires updating the Only-PR ruleset together; the `VHDL: Formal (<engine>)` jobs are not required.

The `VHDL: Spike` job runs `make test-boot` and `make test-priv` in the `ci-elf` image, and the ruleset does not require it yet.

A warning in the formal run is an error. The formal flow scans the GHDL output and the Yosys and SymbiYosys logs after every step, including on the mutants, and fails pointing at the file and line of the warning. The fix is always in the code or in the properties, never in an option that hides the warning (`-Wno-*`). The details are in [docs/en/formal/FORMAL.md](docs/en/formal/FORMAL.md).

The `Python: Lint` CI job runs `ruff`, `pycodestyle`, `pydocstyle` (NumPy convention), `pylint`, `pyright`, `pyrefly`, `deptry`, `complexipy`, `codeclone`, `semgrep` and `uv audit` over the Python files, and the job name is the check the default-branch ruleset requires, so renaming it requires updating the Only-PR ruleset together.

The `Repository: Guides` and `Repository: Tree` jobs run in the `lint.yml` and `tree.yml` workflows, without going through `CI: Reuse`, and the ruleset does not require them yet. `Repository: Guides` runs `riscv-tools check-guides` over the Markdown and the Bash scripts (shellcheck, shfmt and the limit of 100 lines per script), and `Python: Lint` stays the Python job. `Repository: Tree` runs `riscv-tools check-tree --kind core` (followed by `riscv-tools check-names`, which rejects old names), which checks the standard files, the mirror between `docs/pt-br` and `docs/en` and `paths.yaml`. Before the push, run `riscv-tools --root . check-guides --lang markdown,bash` and fix whatever shows up, without suppressing the warning.

The `Repository: Version-Bump` job, of the `version-bump.yml` workflow, requires the pull request to raise the version of `pyproject.toml`, repeated in `uv.lock`, above the version on `main`. Pull requests that only change submodule pointers, documentation or CI files are exempt.

When adding, renaming, or removing any versioned file, immediately update:
- `profiles/*.yaml`
- `tests/python/tests.json`
- `paths.yaml`
- `docs/pt-br/` and `docs/en/`

The lists that name extensions (components and sources of `paths.yaml`, `profiles/`, the matrix, the decoders of the proofs, the boot `#include`s and `misa`) come from the table of extensions of `riscv-tools`. A new extension enters with the `src/<name>/` folder and one row in the table, in the `Tools` repository. After changing files of a folder, run `riscv-tools --root . extensions --write`; `make profiles` fails when any of them is out of date.

The CI runs these checks on every push. On a pull request from someone outside the project, it starts only after a member who can merge approves the run in the pull request page.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](LICENSE).
