"""Provas do alinhador da busca (Zca) e do salto por tabela (Zcmt).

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


def table_jump_proofs(formal: Prover) -> None:
    """Prova do sequenciador do salto por tabela (Zcmt)."""
    print("zcmt_sequencer")
    props = FORMAL / "zcmt_sequencer_props.sv"
    formal.prove_unit(
        Unit(
            SRC / "Zcmt/zcmt_sequencer.vhd",
            "zcmt_sequencer",
            "tj",
            extra=(SRC / "common/src/adder.vhd",),
        ),
        (
            "the port reads only the table entry and only while the stage"
            " waits, never a denied one, and the jalr leaves with the word"
            " the memory answered, or with the entry address on a fault",
            "PASS",
            Proof("tj.v", props, "bmc", 16, "", "tj_safety"),
        ),
        (
            "cover: a jump, a denied one and the wait for an older CSR"
            " instruction are reachable",
            "PASS",
            Proof("tj.v", props, "cover", 8, "-DCOVER", "tj_cover"),
        ),
    )
