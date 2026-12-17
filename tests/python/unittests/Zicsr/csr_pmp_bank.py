"""Testes do csr_pmp_bank, o banco de pmpcfg e pmpaddr."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

PMPCFG0, PMPADDR0 = 0x3A0, 0x3B0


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


async def _write(dut: Dut, addr: int, value: int) -> int:
    """Escreve um CSR e devolve o que ele passa a ler."""
    dut.i_addr.value = addr
    dut.i_wdata.value = value
    dut.i_we.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_we.value = 0
    await Timer(1, unit="ns")
    return int(dut.o_rdata.value)


@cocotb.test()
async def test_warl_and_absent_entries(dut: Dut) -> None:
    """Verifica os campos WARL e que as entradas 16 a 63 leem zero."""
    await _reset(dut)
    check_equal(await _write(dut, PMPCFG0 + 1, 0x02665F7F), 0x00041F1F)
    check_equal(await _write(dut, PMPADDR0, 0xFFFFFFFF), 0xFFFFFFFF)
    check_equal(await _write(dut, PMPADDR0 + 16, 0xFFFFFFFF), 0)
    check_equal(await _write(dut, PMPCFG0 + 4, 0x0F0F0F0F), 0)


@cocotb.test()
async def test_lock_holds_until_reset(dut: Dut) -> None:
    """Verifica a trava da entrada e a do pmpaddr abaixo de um TOR."""
    await _reset(dut)
    await _write(dut, PMPADDR0, 0x100)
    await _write(dut, PMPADDR0 + 1, 0x200)
    check_equal(await _write(dut, PMPCFG0, 0x00008900), 0x00008900)
    check_equal(await _write(dut, PMPCFG0, 0), 0x00008900)
    check_equal(await _write(dut, PMPADDR0 + 1, 0), 0x200)
    check_equal(await _write(dut, PMPADDR0, 0), 0x100)
    check_equal(int(dut.o_locked.value), 1)
