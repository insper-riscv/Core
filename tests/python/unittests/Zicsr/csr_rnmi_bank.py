"""Testes do csr_rnmi_bank, os CSRs da Smrnmi."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

MNEPC, MNCAUSE, MNSTATUS = 0x741, 0x742, 0x744
NMIE = 8


async def _reset(dut: Dut) -> None:
    """Inicia o clock, zera as entradas e aplica o reset."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for port in ("i_addr", "i_wdata", "i_we", "i_nmi_take", "i_pc"):
        getattr(dut, port).value = 0
    dut.i_mnret_take.value = 0
    dut.i_priv_m.value = 1
    dut.i_rst.value = 1
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)


async def _pulse(dut: Dut, port: str) -> None:
    """Liga um evento por um ciclo."""
    getattr(dut, port).value = 1
    await RisingEdge(dut.i_clk)
    getattr(dut, port).value = 0
    await Timer(1, unit="ns")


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
        await _pulse(dut, "i_we")
        check_equal(int(dut.o_nmie.value), 1)
    dut.i_pc.value = 0x1236
    dut.i_priv_m.value = 0
    await _pulse(dut, "i_nmi_take")
    check_equal(int(dut.o_nmie.value), 0)
    check_equal(int(dut.o_mnpp_m.value), 0)
    check_equal(await _read(dut, MNEPC), 0x1234)
    check_equal(await _read(dut, MNCAUSE), 0x80000000)
    await _pulse(dut, "i_mnret_take")
    check_equal(int(dut.o_nmie.value), 1)
