# `tests/python`: Per-Entity Unit Tests (Cocotb + GHDL)

🌐 [Português](README.md) · [English](README.en.md)

Python (cocotb) testbench suite that individually exercises the processor's VHDL entities and the top level `core`, driving their ports directly from the GHDL simulator.

## 1. Directory Structure

```text
tests/python/
├── runner.py                    # Catalog loader and cocotb/GHDL runner
├── tests.json                   # Target catalog: name -> {toplevel, sources, test_module, parameters}
├── unittests/
│   ├── common/                  # Entities of src/shared/ and src/trace/ and reference table (data/riscv_opcodes.csv)
│   ├── core/                    # Pipeline stages
│   ├── I/                       # Entities of the I and E bases
│   ├── M/                       # Decoder, multipliers, divider, fusion and M unit
│   ├── Zicclsm/                 # misaligned_unit
│   ├── Zicntr/                  # tick_divider and csr_file with and without Zicntr
│   ├── Zb*/                     # Zba, Zbb, Zbs, Zbkb, Zbc and Zbkx: decoder and unit of each
│   ├── Zicond/                  # zicond_decode and zicond_unit
│   ├── Zicsr/                   # csr_decode, csr_file and trap_unit
│   ├── Zifencei/                # fencei_unit
│   ├── Zihintntl/               # zihintntl_decode
│   ├── Zihintpause/             # zihintpause_decode
│   ├── Zihpm/                   # hpm_counter_bank and csr_file with Zihpm and Sscofpmf
│   ├── Zimop/                   # zimop_decode
│   └── cores/                   # Top-level core integration tests
├── utils/                       # RVFI record recorder (rvfi.py)
└── sim_build/                   # Per-simulation build artifacts (<group>/<name>/waves.ghw)
```

## 2. Execution

```bash
make test                # Run all active entries in tests.json
make test TEST=ALU       # Run a single target by its catalog name
```

The `SIM` environment variable selects the simulator (defaults to `ghdl`).

## 3. Test Catalog (`tests.json`)

Each key in `tests/python/tests.json` defines a test target with the following fields:

| Field | Meaning |
| :--- | :--- |
| `toplevel` | Name of the VHDL entity under test (for example, `alu`, `reg_file`, `core`) |
| `sources` | List of required VHDL files, relative to the repository root and in compilation dependency order |
| `test_module` | Python module containing the `@cocotb.test()` coroutines |
| `parameters` | Optional dictionary of generics passed to the simulator at elaboration (for example, `{"tick_cycles": 4, "hpm_counters": 4}`); the extensions are not generics, and the entry chooses the `config_pkg` in its `sources` list (`build/configs/<variant>/config_pkg.vhd`, variants of `formal/configs.yaml`) |
| `build_args` / `test_args` | Additional arguments forwarded to GHDL (for example, `["--std=08"]`) |
| `skip` | Optional boolean; when `true`, skips the target during an unfiltered full run |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../LICENSE).
