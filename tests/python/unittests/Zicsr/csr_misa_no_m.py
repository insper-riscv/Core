"""csr_file com HAS_M = false: misa anuncia apenas RV32I."""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zicsr.csr_file import MISA, read, reset


@cocotb.test()
async def test_misa_without_m(dut: Dut) -> None:
    """O bit M (12) fica limpo e os bits MXL e I permanecem."""
    await reset(dut)
    check_equal(await read(dut, MISA), 0x40000100)
