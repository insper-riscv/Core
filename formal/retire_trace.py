"""Provas do registro de retirada, para o run.py.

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


def trace_proofs(formal: Prover) -> None:
    """Provas do registro de retirada: a montagem e o caminho até WB."""
    pkg = (SRC / "trace/trace_pkg.vhd",)
    print("trace_retire")
    props = FORMAL / "trace_retire_props.sv"
    retire = SRC / "trace/trace_retire.vhd"
    formal.prove_unit(
        Unit(
            retire,
            "trace_retire",
            "tr",
            extra=(SRC / "Zca/zc_decompressor.vhd", *pkg),
        ),
        (
            "trap and valid never together, zero for what the instruction"
            " does not use, mask and data of loads and stores, also across a"
            " word (induction)",
            "PASS",
            Proof("tr.v", props, "prove", 2, "", "tr_safety"),
        ),
        (
            "cover: a load and a store across a word, a write to x0, a CSR"
            " read and a trap are reachable",
            "PASS",
            Proof("tr.v", props, "cover", 2, "-DCOVER", "tr_cover"),
        ),
    )
    print("trace_pipe")
    props = FORMAL / "trace_pipe_props.sv"
    pipe = SRC / "trace/trace_pipe.vhd"
    formal.prove_unit(
        Unit(pipe, "trace_pipe", "tp", extra=pkg),
        (
            "the data in WB follows the pipeline enables, intr marks the"
            " first after a trap and the exception pulse lasts one cycle"
            " (bounded, 8 cycles)",
            "PASS",
            Proof("tp.v", props, "bmc", 8, "", "tp_safety"),
        ),
        (
            "cover: the pulse of a stalled MEM exception, a marked"
            " instruction and a stalled EX exception are reachable",
            "PASS",
            Proof("tp.v", props, "cover", 10, "-DCOVER", "tp_cover"),
        ),
    )
