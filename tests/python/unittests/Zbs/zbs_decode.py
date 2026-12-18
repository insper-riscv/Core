"""Testes do zbs_decode.

O decodificador reivindica exatamente as codificações
da Zbs no modelo de referência.
"""

import cocotb

from tests.python.unittests.dut import Dut
from tests.python.utils.bitmanip import of_extensions
from tests.python.utils.bitmanip_checks import check_decoder

WANTED = of_extensions("Zbs")


@cocotb.test()
async def test_zbs_decode(dut: Dut) -> None:
    """Compara o decodificador com o modelo de referência."""
    await check_decoder(dut, WANTED, 7)
