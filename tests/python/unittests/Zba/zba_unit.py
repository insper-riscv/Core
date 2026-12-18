"""Testes do zba_unit.

A unidade calcula o que o modelo de referência calcula para
as instruções da Zba.
"""

import cocotb

from tests.python.unittests.dut import Dut
from tests.python.utils.bitmanip import of_extensions
from tests.python.utils.bitmanip_checks import check_unit

WANTED = of_extensions("Zba")


@cocotb.test()
async def test_zba_unit(dut: Dut) -> None:
    """Compara o resultado com o modelo de referência."""
    await check_unit(dut, WANTED)
