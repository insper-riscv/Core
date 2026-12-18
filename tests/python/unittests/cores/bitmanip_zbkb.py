"""Testes do núcleo só com a Zbkb, sem a Zbb."""

import cocotb

from tests.python.unittests.cores.bitmanip_program import run_and_check
from tests.python.unittests.dut import Dut


@cocotb.test()
async def test_zbkb_alone(dut: Dut) -> None:
    """Executa o programa de bits e confere resultados e traps."""
    await run_and_check(dut, frozenset({"Zbkb"}))
