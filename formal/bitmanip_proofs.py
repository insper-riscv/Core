"""Provas do caminho da manipulação de bits contra o manual.

O ``run.py`` chama ``bitmanip_proofs``; o módulo é à parte para o
``run.py`` não passar do limite de linhas do pylint.
"""

from typing import Protocol

from netlist import BITMANIP_SOURCES, ROOT, Proof, Unit


class Prover(Protocol):
    """O que as provas pedem do ``Formal`` do ``run.py``."""

    def prove_unit(self, unit: Unit, *rows: tuple[str, str, Proof]) -> None:
        """Sintetiza a unidade e confere cada linha de prova."""


FORMAL = ROOT / "formal"
WRAPPERS = ROOT / "tests/vhdl"
# Uma variante com todas as extensões e uma para cada recorte que muda o
# hardware: Zbb sem Zbkb, Zbkb sem Zbb e Zbkc sem Zbc.
VARIANTS = (
    ("bm", ("zba", "zbb", "zbs", "zbc", "zbkb", "zbkc", "zbkx")),
    ("bmzbb", ("zbb",)),
    ("bmzbkb", ("zbkb",)),
    ("bmzbkc", ("zbkc",)),
)


def bitmanip_proofs(formal: Prover) -> None:
    """Prova o decode_hub, o imediato e as unidades de bits.

    Para toda palavra de 32 bits e todo par de operandos, só as
    codificações das extensões ligadas são reivindicadas e o resultado
    é o do manual.
    """
    print("bitmanip")
    wrap = WRAPPERS / "bitmanip_wrap.vhd"
    props = FORMAL / "bitmanip_props.sv"
    for short, names in VARIANTS:
        generics = tuple(f"-gisa_{name}=true" for name in names)
        defines = " ".join(f"-DHAS_{name.upper()}" for name in names)
        label = ", ".join(name.capitalize() for name in names)
        formal.prove_unit(
            Unit(
                wrap,
                "bitmanip_wrap",
                short,
                generics,
                extra=BITMANIP_SOURCES,
            ),
            (
                f"with {label}, exactly the encodings of the manual are"
                " claimed, with their results (induction)",
                "PASS",
                Proof(
                    f"{short}.v", props, "prove", 2, defines, f"{short}_safety"
                ),
            ),
            (
                f"cover: with {label}, claimed and unclaimed words are"
                " reachable",
                "PASS",
                Proof(
                    f"{short}.v",
                    props,
                    "cover",
                    2,
                    f"{defines} -DCOVER",
                    f"{short}_cover",
                ),
            ),
        )
