"""Provas do multdiv inteiro em largura reduzida, para o run.py.

O ``muldiv_props.sv`` roda uma vez para cada circuito de multiplicação e
radix do divisor que os generics escolhem.
"""

from pathlib import Path
from typing import Protocol

from netlist import Proof

PROPS = Path(__file__).with_name("muldiv_props.sv")

# Largura reduzida das provas e a profundidade, que cobre três
# instruções seguidas da mais lenta.
WIDTH = 4
DEPTH = 30

# Circuitos do multdiv: nome, genéricos, stall de uma multiplicação e o
# maior stall de qualquer instrução, na largura reduzida.
VARIANTS: tuple[tuple[str, tuple[str, ...], int, int], ...] = (
    ("fpga_dsp", (), 4, 9),
    ("asic_iter_r2", ("-gmul_impl=asic_iter",), 8, 9),
    (
        "asic_iter_r4_div4",
        ("-gmul_impl=asic_iter", "-gmul_radix=4", "-gdiv_radix=4"),
        6,
        7,
    ),
    ("asic_tree_r2", ("-gmul_impl=asic_tree",), 4, 9),
    (
        "asic_tree_r4_s1",
        ("-gmul_impl=asic_tree", "-gmul_radix=4", "-gmul_stages=1"),
        3,
        9,
    ),
    (
        "asic_tree_r4_s4_div4",
        (
            "-gmul_impl=asic_tree",
            "-gmul_radix=4",
            "-gmul_stages=4",
            "-gdiv_radix=4",
        ),
        6,
        7,
    ),
    ("asic_synth_s3", ("-gmul_impl=asic_synth", "-gmul_stages=3"), 5, 9),
)


class Prover(Protocol):
    """O que estas provas usam do estado de uma execução do run.py."""

    def netlist_tree(
        self,
        name: str,
        generics: tuple[str, ...],
        mutant: tuple[Path, Path] | None = None,
        entity: str = "stage_ex",
    ) -> None:
        """Sintetiza ``entity`` das fontes do repositório."""

    def check(self, label: str, wanted: str, proof: Proof) -> None:
        """Roda a prova e compara com o resultado esperado."""


def muldiv_proofs(formal: Prover) -> None:
    """Prova o multdiv inteiro contra os operadores de referência.

    Parameters
    ----------
    formal : Prover
        Estado da execução.
    """
    print("multdiv")
    base = ("-gisa_m=true", "-gisa_zmmul=true", f"-gdata_width={WIDTH}")
    for name, extra, mul_stall, max_stall in VARIANTS:
        tag = f"md_{name}"
        formal.netlist_tree(tag, (*base, *extra), None, "multdiv")
        defines = (
            f"-DW={WIDTH} -DMUL_STALL={mul_stall} -DMAX_STALL={max_stall}"
        )
        netlist = f"{tag}.v"
        formal.check(
            f"{name}: every result is the reference one, fused or not, with a"
            f" fixed MUL latency (bounded, {DEPTH} cycles)",
            "PASS",
            Proof(netlist, PROPS, "bmc", DEPTH, defines, f"{tag}_safety"),
        )
        formal.check(
            f"{name}: cover: fused and unfused ends of both families",
            "PASS",
            Proof(
                netlist,
                PROPS,
                "cover",
                DEPTH,
                f"{defines} -DCOVER",
                f"{tag}_cover",
            ),
        )
