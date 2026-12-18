"""Testa partial_products: a soma dos pontos é o produto.

A matriz pesada pelas colunas, módulo 2 ** (2 * data_width), é o produto
com sinal dos dois operandos de data_width + 1 bits.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import Prng, check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.M.multiplier_common import edges, signed

EXHAUSTIVE_WIDTH = 5
RANDOM_PAIRS = 500


@cocotb.test()
async def test_dots_add_up_to_the_product(dut: Dut) -> None:
    """Soma a matriz e compara com o produto de referência."""
    width = len(dut.i_multiplicand) - 1
    rows = len(dut.o_dots)
    if width <= EXHAUSTIVE_WIDTH:
        pairs = [(a, b) for a in range(2 << width) for b in range(2 << width)]
    else:
        rng = Prng(5)
        both = [*edges(width + 1)]
        pairs = [(a, b) for a in both for b in both] + [
            (rng.getrandbits(width + 1), rng.getrandbits(width + 1))
            for _ in range(RANDOM_PAIRS)
        ]
    for a, b in pairs:
        dut.i_multiplicand.value = a
        dut.i_multiplier.value = b
        await Timer(1, unit="ns")
        total = sum(int(dut.o_dots[row].value) for row in range(rows))
        want = signed(a, width + 1) * signed(b, width + 1)
        check_equal(
            total % (1 << (2 * width)),
            want % (1 << (2 * width)),
            f"{a:#x} * {b:#x}",
        )
