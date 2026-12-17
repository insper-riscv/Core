"""Testes do zbb_unit.

A unidade calcula o que o modelo de referência calcula para
as instruções da Zbb.
"""

import cocotb

from tests.python.unittests.dut import Dut
from tests.python.utils.bitmanip import of_extensions
from tests.python.utils.bitmanip_checks import check_unit

WANTED = tuple(i for i in of_extensions("Zbb") if "Zbkb" not in i.extensions)


@cocotb.test()
async def test_zbb_unit(dut: Dut) -> None:
    """Compara o resultado com o modelo de referência."""
    await check_unit(dut, WANTED)
