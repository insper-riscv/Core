"""Testes do csr_file com IS_BASE_E e sem M: misa anuncia só RV32E."""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zicsr.csr_file import MISA, read, reset


@cocotb.test()
async def test_misa_rve_without_m(dut: Dut) -> None:
    """Verifica que o bit E (4) troca o bit I (8) e o M fica 0."""
    await reset(dut)
    check_equal(await read(dut, MISA), 0x40000010)
