"""Testes do csr_hpm_bank, o banco dos contadores de eventos."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

MHPMCOUNTER3, HPMCOUNTER3 = 0xB03, 0xC03
# Menor índice de contador que o banco responde
FIRST_INDEX = 3
RANGES = (0x320, 0xB00, 0xB80, 0xC00, 0xC80)


async def _reset(dut: Dut) -> None:
    """Inicia o clock, zera as entradas e aplica o reset."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for port in (
        dut.i_addr,
        dut.i_op,
        dut.i_wdata,
        dut.i_we,
        dut.i_sel_inhibit,
        dut.i_events,
    ):
        port.value = 0
    dut.i_rst.value = 1
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)


@cocotb.test()
async def test_answers_indexes_3_to_31(dut: Dut) -> None:
    """Verifica os 4096 endereços, sem mcountinhibit nem os fixos."""
    await _reset(dut)
    for addr in range(4096):
        dut.i_addr.value = addr
        await Timer(1, unit="ns")
        own = addr & 0xFE0 in RANGES and addr & 0x1F >= FIRST_INDEX
        check_equal(int(dut.o_known.value), int(own), f"{addr:#x}")
        if not own:
            check_equal(int(dut.o_rdata.value), 0, f"{addr:#x}")


@cocotb.test()
async def test_write_is_read_by_the_mirror(dut: Dut) -> None:
    """Verifica a escrita em mhpmcounter3 e o espelho."""
    await _reset(dut)
    dut.i_addr.value = MHPMCOUNTER3
    dut.i_op.value = 0b001
    dut.i_wdata.value = 55
    dut.i_we.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_we.value = 0
    for addr in (MHPMCOUNTER3, HPMCOUNTER3):
        dut.i_addr.value = addr
        await Timer(1, unit="ns")
        check_equal(int(dut.o_rdata.value), 55, f"{addr:#x}")
