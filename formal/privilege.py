"""Provas do modo U, da PMP e da Smrnmi, chamadas pelo run.py."""

from typing import Protocol

from netlist import ROOT, SMEPMP_PROBES, SRC, Proof, Unit

FORMAL = ROOT / "formal"
FETCH_SOURCES = (SRC / "Smpmp/pmp_fetch.vhd", SRC / "core/fetch_access.vhd")
FETCH_GENERICS = (
    "-gisa_zca=true",
    "-gpriv_pmp_entries=16",
    "-gpriv_access_faults=true",
)


class Prover(Protocol):
    """O que as provas pedem ao executor do run.py."""

    def prove_unit(self, unit: Unit, *rows: tuple[str, str, Proof]) -> None:
        """Sintetiza a netlist da unidade e roda as provas sobre ela."""


def fetch_guard_proofs(formal: Prover) -> None:
    """Prova da busca das duas palavras de uma instrução."""
    props = FORMAL / "fetch_guard_props.sv"
    formal.prove_unit(
        Unit(
            ROOT / "tests/vhdl/fetch_guard_wrap.vhd",
            "fetch_guard_wrap",
            "fguard",
            FETCH_GENERICS,
            extra=FETCH_SOURCES,
        ),
        (
            "every word of the instruction passes the PMP and the map, mtval"
            " gets the first failing part",
            "PASS",
            Proof("fguard.v", props, "prove", 2, "", "fguard_safety"),
        ),
        (
            "cover: the second word alone is denied or not executable",
            "PASS",
            Proof("fguard.v", props, "cover", 2, "-DCOVER", "fguard_cover"),
        ),
    )


def smepmp_proofs(formal: Prover) -> None:
    """Provas do verificador e do banco da PMP com a Smepmp."""
    units = (
        (
            "Smpmp/pmp_check",
            "pmpsc",
            "pmp_smepmp_check",
            "pmp_check with mseccfg follows the truth table of the manual",
            2,
            (),
        ),
        (
            "Smpmp/csr_pmp_bank",
            "pmpsb",
            "pmp_smepmp_bank",
            "mseccfg is sticky and Smepmp keeps the locked rules",
            4,
            SMEPMP_PROBES,
        ),
    )
    for unit, name, props, label, depth, probes in units:
        source = SRC / f"{unit}.vhd"
        path = FORMAL / f"{props}_props.sv"
        generics = ("-gpriv_pmp_entries=16", "-gisa_smepmp=true")
        formal.prove_unit(
            Unit(source, source.stem, name, generics, replaces=source),
            (
                f"{label} (induction)",
                "PASS",
                Proof(
                    f"{name}.v",
                    path,
                    "prove",
                    depth,
                    "",
                    f"{name}_safety",
                    probes,
                ),
            ),
            (
                f"cover: {source.stem} with Smepmp",
                "PASS",
                Proof(
                    f"{name}.v",
                    path,
                    "cover",
                    8,
                    "-DCOVER",
                    f"{name}_cover",
                    probes,
                ),
            ),
        )


def privilege_proofs(formal: Prover) -> None:
    """Provas do modo U, da PMP e da Smrnmi."""
    print("user mode, PMP and Smrnmi")
    units = (
        (
            "Smpmp/pmp_check",
            "pmpc",
            ("-gpriv_pmp_entries=16",),
            "pmp_check",
            "the lowest matching PMP entry decides, as the reference model",
        ),
        (
            "Smpmp/csr_pmp_bank",
            "pmpb",
            ("-gpriv_pmp_entries=16",),
            "pmp_bank",
            "pmpcfg is WARL, locked entries keep their value, the NAPOT mask"
            " follows pmpaddr",
        ),
        (
            "U/csr_umode_bank",
            "umode",
            ("-gisa_u=true", "-gisa_zicntr=true"),
            "priv",
            "privilege mode, MPP, MPRV and the CSRs denied to U mode",
        ),
        (
            "Smrnmi/csr_rnmi_bank",
            "rnmi",
            ("-gisa_smrnmi=true", "-gisa_u=true"),
            "rnmi",
            "NMIE is set-only and an NMI saves the state",
        ),
    )
    for unit, name, generics, props, label in units:
        source = SRC / f"{unit}.vhd"
        entity = source.stem
        path = FORMAL / f"{props}_props.sv"
        depth = 3 if entity == "pmp_check" else 4
        probes: tuple[str, ...] = ()
        if entity == "csr_umode_bank":
            probes = ("pr_counteren=dut.counteren_q",)
        formal.prove_unit(
            Unit(source, entity, name, generics, replaces=source),
            (
                f"{label} (induction)",
                "PASS",
                Proof(
                    f"{name}.v",
                    path,
                    "prove",
                    depth,
                    "",
                    f"{name}_safety",
                    probes,
                ),
            ),
            (
                f"cover: {entity}",
                "PASS",
                Proof(
                    f"{name}.v",
                    path,
                    "cover",
                    8,
                    "-DCOVER",
                    f"{name}_cover",
                    probes,
                ),
            ),
        )
    fetch_guard_proofs(formal)
    smepmp_proofs(formal)
    trap = SRC / "Zicsr/trap_unit.vhd"
    props = FORMAL / "trap_priv_props.sv"
    formal.prove_unit(
        Unit(
            trap,
            "trap_unit",
            "trapp",
            (
                "-gisa_u=true",
                "-gisa_smrnmi=true",
                "-gpriv_access_faults=true",
            ),
        ),
        (
            "ECALL cause by mode, MRET/MNRET/WFI illegal in U, NMI first"
            " (induction)",
            "PASS",
            Proof("trapp.v", props, "prove", 2, "", "trapp_safety"),
        ),
        (
            "cover: trap_unit privilege",
            "PASS",
            Proof("trapp.v", props, "cover", 2, "-DCOVER", "trapp_cover"),
        ),
    )
