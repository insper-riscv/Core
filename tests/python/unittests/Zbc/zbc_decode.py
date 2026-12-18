"""Testes do zbc_decode.

O decodificador reivindica exatamente as codificações
da Zbc e da Zbkc no modelo de referência.
"""

import cocotb

from tests.python.unittests.dut import Dut
from tests.python.utils.bitmanip import of_extensions
from tests.python.utils.bitmanip_checks import check_decoder

WANTED = of_extensions("Zbc")


@cocotb.test()
async def test_zbc_decode(dut: Dut) -> None:
    """Compara o decodificador com o modelo de referência."""
    await check_decoder(dut, WANTED, 9)
