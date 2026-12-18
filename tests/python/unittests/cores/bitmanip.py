"""Testes do núcleo com todas as extensões de bits."""

import cocotb

from tests.python.unittests.cores.bitmanip_program import run_and_check
from tests.python.unittests.dut import Dut


@cocotb.test()
async def test_every_instruction(dut: Dut) -> None:
    """Executa o programa de bits e confere resultados e traps."""
    every = {"Zba", "Zbb", "Zbs", "Zbc", "Zbkb", "Zbkc", "Zbkx"}
    await run_and_check(dut, frozenset(every))
