"""Provas do modo de depuração (Sdext), chamadas pelo run.py."""

from typing import Protocol

from netlist import ROOT, SRC, Proof, Unit

FORMAL = ROOT / "formal"
GENERICS = ("-gisa_zicsr=true", "-gisa_sdext=true")
# Entidade, prefixo, modo e profundidade da prova, e rótulo.
UNITS = (
    (
        "debug_ctrl",
        "dbgc",
        "bmc",
        12,
        "Debug Mode is entered and left only as allowed, one debug"
        " instruction at a time (BMC)",
    ),
    (
        "csr_debug_bank",
        "dbgb",
        "prove",
        4,
        "the debug CSRs exist only in Debug Mode and an entry saves dpc"
        " (induction)",
    ),
    (
        "debug_instr_filter",
        "dbgf",
        "prove",
        2,
        "no control transfer or trap return reaches the pipeline in Debug"
        " Mode (induction)",
    ),
)


class Prover(Protocol):
    """O que as provas pedem ao executor do run.py."""

    def prove_unit(self, unit: Unit, *rows: tuple[str, str, Proof]) -> None:
        """Sintetiza a netlist da unidade e roda as provas sobre ela."""


def sdext_proofs(formal: Prover) -> None:
    """Provas do controle, do banco de CSRs e do filtro."""
    print("debug mode (Sdext)")
    for entity, name, mode, depth, label in UNITS:
        source = SRC / f"Sdext/{entity}.vhd"
        props = FORMAL / f"{entity}_props.sv"
        formal.prove_unit(
            Unit(source, entity, name, GENERICS, replaces=source),
            (
                label,
                "PASS",
                Proof(f"{name}.v", props, mode, depth, "", f"{name}_safety"),
            ),
            (
                f"cover: {entity}",
                "PASS",
                Proof(
                    f"{name}.v",
                    props,
                    "cover",
                    12,
                    "-DCOVER",
                    f"{name}_cover",
                ),
            ),
        )
