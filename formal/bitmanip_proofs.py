"""Provas do caminho da manipulação de bits contra o manual.

O ``run.py`` chama ``bitmanip_proofs``; o módulo é à parte para o
``run.py`` não passar do limite de linhas do pylint.
"""

from typing import Protocol

from netlist import BITMANIP_SOURCES, ROOT, SRC, Proof, Unit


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


def units_proofs(formal: Prover) -> None:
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


def bitmanip_ex_proofs(formal: Prover) -> None:
    """Prova a espera das operações lentas contra o bitmanip_units.

    Do reset, com a entrada parada enquanto o pipeline está retido, uma
    instrução válida em EX só espera um ciclo e, fora dele, entrega o
    resultado do bitmanip_units.
    """
    print("bitmanip_ex")
    props = FORMAL / "bitmanip_ex_props.sv"
    names = ("zba", "zbb", "zbs", "zbc", "zbkb", "zbkc", "zbkx")
    generics = tuple(f"-gisa_{name}=true" for name in names)
    unit = Unit(
        WRAPPERS / "bitmanip_ex_wrap.vhd",
        "bitmanip_ex_wrap",
        "bmx",
        generics,
        extra=(*BITMANIP_SOURCES, SRC / "core/bitmanip_ex.vhd"),
    )
    formal.prove_unit(
        unit,
        (
            "a valid instruction waits at most one cycle, with a zero"
            " result, and every other cycle gives the result of the units"
            " (bounded, 8 cycles)",
            "PASS",
            Proof("bmx.v", props, "bmc", 8, "", "bmx_safety"),
        ),
        (
            "cover: a wait, a result after the wait and a one-cycle result"
            " are reachable",
            "PASS",
            Proof("bmx.v", props, "cover", 8, "-DCOVER", "bmx_cover"),
        ),
    )


def bitmanip_proofs(formal: Prover) -> None:
    """Roda as provas de bits: as das unidades e a da espera."""
    units_proofs(formal)
    bitmanip_ex_proofs(formal)
