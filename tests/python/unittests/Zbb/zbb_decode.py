"""Testes do zbb_decode.

O decodificador reivindica exatamente as codificações
da Zbb no modelo de referência.
"""

import cocotb

from tests.python.unittests.dut import Dut
from tests.python.utils.bitmanip import of_extensions
from tests.python.utils.bitmanip_checks import check_decoder

WANTED = tuple(i for i in of_extensions("Zbb") if "Zbkb" not in i.extensions)


@cocotb.test()
async def test_zbb_decode(dut: Dut) -> None:
    """Compara o decodificador com o modelo de referência."""
    await check_decoder(dut, WANTED, 6)
