"""Testa o multiplicador em árvore (ASIC_TREE).

tree_multiplier, radix 2 e 4, com 1 a 4 estágios: o produto contra a
referência e a latência de stages + 1 ciclos, a mesma do `*`.
"""

import cocotb

from tests.python.unittests.dut import Dut
from tests.python.unittests.M.multiplier_common import (
    check_latency,
    reset,
    test_abort_cancels_the_product,
    test_edge_operands,
    test_random_operands,
)

# Os testes importados são coletados deste módulo pelo cocotb.
SHARED_TESTS = (
    test_abort_cancels_the_product,
    test_edge_operands,
    test_random_operands,
)


@cocotb.test()
async def test_latency_follows_the_stages(dut: Dut) -> None:
    """Verifica a latência fixa de stages + 1 ciclos."""
    await reset(dut)
    await check_latency(dut, int(dut.stages.value) + 1)
