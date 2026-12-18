"""Testes do núcleo sem nenhuma extensão de bits."""

import cocotb

from tests.python.unittests.cores.bitmanip_program import run_and_check
from tests.python.unittests.dut import Dut


@cocotb.test()
async def test_all_illegal_when_off(dut: Dut) -> None:
    """Executa o programa de bits e confere resultados e traps."""
    await run_and_check(dut, frozenset())
