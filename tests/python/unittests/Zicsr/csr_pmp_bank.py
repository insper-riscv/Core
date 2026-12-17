"""Testes do csr_pmp_bank, o banco de pmpcfg e pmpaddr."""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zicsr.bank_support import reset_bank, write_csr

PMPCFG0, PMPADDR0 = 0x3A0, 0x3B0


async def _reset(dut: Dut) -> None:
    """Zera as entradas e aplica o reset."""
    await reset_bank(dut, ("i_addr", "i_wdata", "i_we"))


@cocotb.test()
async def test_warl_and_absent_entries(dut: Dut) -> None:
    """Verifica os campos WARL e que as entradas 16 a 63 leem zero."""
    await _reset(dut)
    check_equal(await write_csr(dut, PMPCFG0 + 1, 0x02665F7F), 0x00041F1F)
    check_equal(await write_csr(dut, PMPADDR0, 0xFFFFFFFF), 0xFFFFFFFF)
    check_equal(await write_csr(dut, PMPADDR0 + 16, 0xFFFFFFFF), 0)
    check_equal(await write_csr(dut, PMPCFG0 + 4, 0x0F0F0F0F), 0)


@cocotb.test()
async def test_lock_holds_until_reset(dut: Dut) -> None:
    """Verifica a trava da entrada e a do pmpaddr abaixo de um TOR."""
    await _reset(dut)
    await write_csr(dut, PMPADDR0, 0x100)
    await write_csr(dut, PMPADDR0 + 1, 0x200)
    check_equal(await write_csr(dut, PMPCFG0, 0x00008900), 0x00008900)
    check_equal(await write_csr(dut, PMPCFG0, 0), 0x00008900)
    check_equal(await write_csr(dut, PMPADDR0 + 1, 0), 0x200)
    check_equal(await write_csr(dut, PMPADDR0, 0), 0x100)
    check_equal(int(dut.o_locked.value), 1)
