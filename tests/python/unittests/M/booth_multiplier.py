"""Testa o multiplicador sequencial de Booth (ASIC_ITER).

booth_multiplier_rv32, radix 2 e 4: uma iteração por dígito do
multiplicador de data_width + 1 bits, mais dois ciclos.
"""

import cocotb

from tests.python.unittests.dut import Dut
from tests.python.unittests.M.multiplier_common import (
    check_latency,
    reset,
    test_abort_cancels_the_product,
    test_edge_operands,
    test_random_operands,
    width_of,
)

# Os testes importados são coletados deste módulo pelo cocotb.
SHARED_TESTS = (
    test_abort_cancels_the_product,
    test_edge_operands,
    test_random_operands,
)


@cocotb.test()
async def test_latency_follows_the_radix(dut: Dut) -> None:
    """Verifica a latência fixa de cada radix."""
    await reset(dut)
    step = int(dut.radix.value) // 2
    iterations = (width_of(dut) + step) // step
    await check_latency(dut, iterations + 2)
