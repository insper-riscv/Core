"""Provas do alinhador da busca (Zca), para o run.py.

O módulo é à parte para o ``run.py`` não passar do limite de linhas do
pylint.
"""

from typing import Protocol

from netlist import ROOT, SRC, Proof, Unit


class Prover(Protocol):
    """O que as provas pedem do ``Formal`` do ``run.py``."""

    def prove_unit(self, unit: Unit, *rows: tuple[str, str, Proof]) -> None:
        """Sintetiza a unidade e confere cada linha de prova."""


FORMAL = ROOT / "formal"

FA_PROBES = ("pr_buf=dut.buf_q", "pr_valid=dut.buf_valid_q")


def compressed_proofs(formal: Prover) -> None:
    """Prova do alinhador da busca (Zca)."""
    print("fetch_aligner")
    props = FORMAL / "fetch_aligner_props.sv"
    aligner = SRC / "Zca/fetch_aligner.vhd"
    formal.prove_unit(
        Unit(
            aligner,
            "fetch_aligner",
            "fa",
            extra=(SRC / "common/src/adder.vhd",),
        ),
        (
            "every answered and complete instruction is the one in memory at"
            " the PC, the address is the word of the PC or the next one and"
            " the announced next address is the one read (induction)",
            "PASS",
            Proof(
                "fa.v", props, "prove", 4, "-DPROBES", "fa_safety", FA_PROBES
            ),
        ),
        (
            "cover: a split instruction, a partial one, one out of the half"
            " word register and a wait are reachable",
            "PASS",
            Proof("fa.v", props, "cover", 6, "-DCOVER", "fa_cover"),
        ),
    )
