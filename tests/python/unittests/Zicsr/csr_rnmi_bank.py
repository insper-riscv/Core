"""Testes do csr_rnmi_bank, os CSRs da Smrnmi."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zicsr.bank_support import pulse, reset_bank

MNEPC, MNCAUSE, MNSTATUS = 0x741, 0x742, 0x744
NMIE = 8


async def _reset(dut: Dut) -> None:
    """Zera as entradas e aplica o reset."""
    ports = ("i_addr", "i_wdata", "i_we", "i_nmi_take", "i_pc")
    await reset_bank(dut, (*ports, "i_mnret_take"))
    dut.i_priv_m.value = 1


async def _read(dut: Dut, addr: int) -> int:
    """Lê um CSR."""
    dut.i_addr.value = addr
    await Timer(1, unit="ns")
    return int(dut.o_rdata.value)


@cocotb.test()
async def test_nmie_is_set_only(dut: Dut) -> None:
    """Verifica que NMIE sai do reset em 0 e só a NMI o desliga."""
    await _reset(dut)
    check_equal(await _read(dut, MNSTATUS) & NMIE, 0)
    for value in (NMIE, 0):
        dut.i_wdata.value = value
        await pulse(dut, "i_we")
        check_equal(int(dut.o_nmie.value), 1)
    dut.i_pc.value = 0x1236
    dut.i_priv_m.value = 0
    await pulse(dut, "i_nmi_take")
    check_equal(int(dut.o_nmie.value), 0)
    check_equal(int(dut.o_mnpp_m.value), 0)
    check_equal(await _read(dut, MNEPC), 0x1234)
    check_equal(await _read(dut, MNCAUSE), 0x80000000)
    await pulse(dut, "i_mnret_take")
    check_equal(int(dut.o_nmie.value), 1)
