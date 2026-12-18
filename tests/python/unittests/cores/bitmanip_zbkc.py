"""Testes do núcleo só com a Zbkc, sem a Zbc."""

import cocotb

from tests.python.unittests.cores.bitmanip_program import run_and_check
from tests.python.unittests.dut import Dut


@cocotb.test()
async def test_zbkc_alone(dut: Dut) -> None:
    """Executa o programa de bits e confere resultados e traps."""
    await run_and_check(dut, frozenset({"Zbkc"}))
