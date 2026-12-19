"""Testes do csr_mseccfg_bank: bits pegajosos e a trava do RLB."""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal
from tests.python.unittests.Smepmp.reference import MML, MMWP, RLB
from tests.python.unittests.Zicsr.bank_support import reset_bank, write_csr

MSECCFG, MSECCFGH = 0x747, 0x757
PORTS = ("i_addr", "i_wdata", "i_we", "i_any_locked")


@cocotb.test()
async def sticky_bits_and_rule_locking_bypass(dut: Dut) -> None:
    """MML e MMWP não voltam a 0, e RLB obedece às travas.

    Parameters
    ----------
    dut : Dut
        Topo ``csr_mseccfg_bank``.
    """
    await reset_bank(dut, PORTS)
    check_equal(await write_csr(dut, MSECCFG, RLB), RLB)
    signal(dut, "i_any_locked").value = 1
    # com RLB em 1 as travas não impedem a escrita, nem a de zerá-lo
    check_equal(await write_csr(dut, MSECCFG, RLB | MML), RLB | MML)
    check_equal(await write_csr(dut, MSECCFG, 0), MML)
    # zerado com uma entrada travada, RLB não volta
    check_equal(await write_csr(dut, MSECCFG, RLB | MMWP), MML | MMWP)
    check_equal(await write_csr(dut, MSECCFG, 0), MML | MMWP)
    check_equal(int(signal(dut, "o_secfg").value), MML | MMWP)
    check_equal(await write_csr(dut, MSECCFGH, 0xFFFFFFFF), 0)
    check_equal(int(signal(dut, "o_known").value), 1)


@cocotb.test()
async def other_addresses_are_not_claimed(dut: Dut) -> None:
    """Fora de mseccfg e mseccfgh o banco não responde.

    Parameters
    ----------
    dut : Dut
        Topo ``csr_mseccfg_bank``.
    """
    await reset_bank(dut, PORTS)
    check_equal(await write_csr(dut, 0x3A0, 7), 0)
    check_equal(int(signal(dut, "o_known").value), 0)
