# Core Profiles

A profile is a combination of RISC-V extensions that the `core` implements, selected by the constants of the `config_pkg`. This document describes the files that define the profiles, the rules that generate the full matrix, and the reference profiles kept in `profiles/`.

## 1. Files

| File | Content |
| :--- | :--- |
| `profiles/matrix.yaml` | The bases (RV32I and RV32E), the extensions with the `config_pkg` constant that turns each one on, and the rules between them |
| `profiles/<profile>.yaml` | One reference profile, with `extensions`, `top`, `config` (the `config_pkg` constants that differ from the default package), `generics` (what is still a generic of the `core`, `hpm_counters` and `hpm_width`) and the `sources` list in GHDL dependency order |
| `paths.yaml` | A `provides` section with the sources of each component of `src/` and the dependencies between components |

## 2. Matrix

The matrix is the single source of the valid profiles. The command `riscv-tools profiles --spec profiles/matrix.yaml` expands it into 2,082,816 profiles, and the `profile-matrix` target of the `Makefile`, which builds a fixed sample of `MATRIX_SAMPLE` profiles (96 by default, because of the 15-minute limit of the CI job), with each base and each extension alone and combinations spread over the matrix (`riscv-tools profiles --sample`), writes the `config_pkg` of each one (`formal/build_profile.sh`, which swaps the default package of `src/common` for a variant of `formal/config_variant.sh`), analyzes the sources with it and elaborates the `core`, in parallel.

### 2.1. Bases and extensions

| Item | Constant | Note |
| :--- | :--- | :--- |
| RV32I | `RVE = false` | Base with 32 registers |
| RV32E | `RVE = true` | Base with 16 registers |
| Zicclsm | `ISA_ZICCLSM` | Misaligned accesses handled in hardware |
| Zicsr | `ISA_ZICSR` | CSR bank and traps |
| Zicntr | `ISA_ZICNTR` | Implies Zicsr |
| Zihpm | `ISA_ZIHPM` | Implies Zicsr; parameterized by `hpm_counters` and `hpm_width` |
| Zifencei | `ISA_ZIFENCEI` | `FENCE.I` instruction |
| Zimop | `ISA_ZIMOP` | The 40 `mop.r.n` and `mop.rr.n` encodings |
| Zicond | `ISA_ZICOND` | `czero.eqz` and `czero.nez` |
| Zmmul | `ISA_ZMMUL` | Multiplication without division |
| B | `ISA_B` | Group of Zba, Zbb and Zbs; implies the three |
| Zba, Zbb, Zbs | `ISA_ZBA`, `ISA_ZBB`, `ISA_ZBS` | Bit manipulation: addresses, basic and single-bit |
| Zbc, Zbkc | `ISA_ZBC`, `ISA_ZBKC` | Carry-less multiplication; Zbc implies Zbkc |
| Zbkb, Zbkx | `ISA_ZBKB`, `ISA_ZBKX` | Bit manipulation and permutation for cryptography |
| Zca | `ISA_ZCA` | 16-bit compressed instructions |
| Zcb, Zcmp, Zcmop | `ISA_ZCB`, `ISA_ZCMP`, `ISA_ZCMOP` | Compressed byte and halfword, push and pop, may-be-operations; imply Zca |
| Zilsd, Zclsd | `ISA_ZILSD`, `ISA_ZCLSD` | Register pair load and store, and the compressed form; Zclsd implies Zilsd and Zca |
| M | `ISA_M` | Multiplication and division; implies Zmmul |
| Zcmt | `ISA_ZCMT` | Table jump; implies Zca and Zicsr |
| Zce | `ISA_ZCE` | Group of Zca, Zcb, Zcmp and Zcmt; implies the four and Zicsr |

### 2.2. Rules between extensions

| Rule | Effect |
| :--- | :--- |
| M and Zmmul never appear together in a name | M turns Zmmul on, and the profile name carries only M |
| Zicsr is exclusive with Zicntr and with Zihpm | The counters are CSRs, so the name of a profile with either never cites Zicsr |
| Zicntr and Zihpm can coexist | The name carries `zicntr_zihpm` |

### 2.3. Profile name

The name starts with the base (`rv32i` or `rv32e`), with `m` appended directly when M is on, and then the names of the other extensions in lower case, in the order of the `extensions` list of `matrix.yaml`. A test profile outside the generated names carries the suffix `_reduced`.

## 3. Reference profiles

| Profile | Extensions | Constants and generics besides the extension ones |
| :--- | :--- | :--- |
| `rv32i` | I | `ISA_M = false`, `ISA_ZICCLSM = false` |
| `rv32i_zmmul` | I, Zmmul | `ISA_M = false`, `ISA_ZICCLSM = false` |
| `rv32im` | I, M | `ISA_ZICCLSM = false` |
| `rv32im_zicsr` | I, M, Zicsr | `ISA_ZICCLSM = false` |
| `rv32im_zicsr_irq` | I, M, Zicsr | `ISA_ZICCLSM = false`, `PRIV_M_INTERRUPTS = true` |
| `rv32im_zicsr_zifencei` | I, M, Zicsr, Zifencei | `ISA_ZICCLSM = false` |
| `rv32im_zicclsm_zicntr_zifencei` | I, M, Zicclsm, Zicntr, Zifencei | |
| `rv32im_zicclsm_zicntr_zihpm_zifencei` | I, M, Zicclsm, Zicntr, Zihpm, Zifencei | `hpm_counters => 29`, `hpm_width => 64` |
| `rv32im_zicclsm_zicntr_zihpm_zifencei_reduced` | the same | `hpm_counters => 4`, `hpm_width => 40` |
| `rv32im_zimop` | I, M, Zimop | `ISA_ZICCLSM = false` |
| `rv32im_zicond` | I, M, Zicond | `ISA_ZICCLSM = false` |

Every reference profile has `top: core` and analyzes the same extension units that the `core` instantiates directly. Units disabled by the constant leave the elaboration when the `generate` statements are evaluated, so the `sources` list does not change with the constant.

## 4. Components of `src/`

The `provides` section of `paths.yaml` splits `src/` into components, one per folder with VHDL sources, plus the `constants` component, which gathers the constant packages of the folders because the decoders and units of one folder read the constants of the others, and the `boot` component, which gathers the assembly fragments (`boot.inc`).

| Component | Depends on |
| :--- | :--- |
| `constants`, `boot` | none |
| `shared`, `I-E`, `M`, `Zicclsm`, `Zicntr`, `Zicond`, `Zifencei`, `Zimop`, `Zihintntl`, `Zihintpause`, `Zca`, `Zilsd`, `Zba`, `Zbb`, `Zbs`, `Zbkb`, `Zbc`, `Zbkx`, `Smrnmi`, `Smepmp`, `U`, `Sdext`, `Sdtrig`, `trace` | `constants` |
| `Zihpm` | `constants`, `Zicntr` |
| `Zcmp`, `Zcmt` | `constants`, `Zca` |
| `Smpmp` | `constants`, `Smepmp` |
| `Zicsr` | `constants`, `Zicntr`, `Zihpm`, `Zcmt`, `Sdext`, `Sdtrig`, `Smrnmi`, `U`, `Smpmp` |
| `core` | `constants`, `shared`, `I-E`, `M`, `Zicclsm`, `Zicond`, `Zicsr`, `Zifencei`, `Zimop`, `Zihintntl`, `Zihintpause`, `Zba`, `Zbb`, `Zbs`, `Zbkb`, `Zbc`, `Zbkx`, `trace`, `Zcmp`, `Zilsd` |

Each component lists in `requires` the blocks of `src/common/` (the Common-Components submodule) it uses, as `Common-Components/<component>`, and `riscv-tools sources core` resolves them in the manifest of the submodule. The order of the sources inside each component is the GHDL dependency order, and `check-paths` confirms that every listed file exists.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../../LICENSE).
