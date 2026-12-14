"""Testes do csr_inhibit_bank, o banco do mcountinhibit."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

MCOUNTINHIBIT = 0x320


async def _reset(dut: Dut) -> None:
    """Inicia o clock, zera as entradas e aplica o reset."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for port in (dut.i_addr, dut.i_wdata, dut.i_we):
        port.value = 0
    dut.i_rst.value = 1
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)


@cocotb.test()
async def test_answers_only_mcountinhibit(dut: Dut) -> None:
    """Verifica os 4096 endereços."""
    await _reset(dut)
    for addr in range(4096):
        dut.i_addr.value = addr
        await Timer(1, unit="ns")
        check_equal(int(dut.o_known.value), int(addr == MCOUNTINHIBIT))


@cocotb.test()
async def test_keeps_cy_and_ir(dut: Dut) -> None:
    """Verifica que os bits CY e IR são gravados e o TM não."""
    await _reset(dut)
    dut.i_addr.value = MCOUNTINHIBIT
    dut.i_wdata.value = 0xFFFFFFFF
    dut.i_we.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_we.value = 0
    await Timer(1, unit="ns")
    check_equal(int(dut.o_rdata.value), 0b101)
    check_equal(int(dut.o_inhibit.value), 0b101)
    dut.i_addr.value = 0
    await Timer(1, unit="ns")
    check_equal(int(dut.o_rdata.value), 0)
    check_equal(int(dut.o_inhibit.value), 0b101)
