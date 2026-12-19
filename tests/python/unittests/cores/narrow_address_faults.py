"""Falhas de acesso do núcleo com endereço físico de 14 bits."""

import cocotb

from tests.python.unittests.cores.narrow_address import (
    FAULTS,
    FAULTS_EXPECTED,
    run_and_check,
)
from tests.python.unittests.dut import Dut


@cocotb.test()
async def test_beyond_the_space_faults(dut: Dut) -> None:
    """Load, store e busca acima de ADDR_BITS geram falha de acesso.

    Parameters
    ----------
    dut : Dut
        Núcleo com a variante ``narrow_faults``.
    """
    await run_and_check(dut, FAULTS, FAULTS_EXPECTED)
