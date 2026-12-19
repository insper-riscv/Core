"""Teste do banco de CSRs dos gatilhos."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

TSELECT = 0x7A0
TDATA1 = 0x7A1
TDATA2 = 0x7A2
TINFO = 0x7A4
TCONTROL = 0x7A5
ICOUNT = 8
EXECUTE_M = 6 << 28 | 1 << 6 | 4
DMODE_DEBUG = 1 << 27 | 1 << 12
ICOUNT_ONE = 3 << 28 | 1 << 10 | 1 << 9
INPUTS = (
    "i_addr",
    "i_wdata",
    "i_we",
    "i_mode",
    "i_trap_take",
    "i_trap_cause",
    "i_mret_take",
    "i_step_done",
    "i_pend_taken",
)


async def _write(dut: Dut, address: int, value: int) -> None:
    """Escreve um CSR num ciclo.

    Parameters
    ----------
    dut : Dut
        O banco.
    address : int
        Endereço do CSR.
    value : int
        Valor.
    """
    dut.i_addr.value = address
    dut.i_wdata.value = value
    dut.i_we.value = 1
    await FallingEdge(dut.i_clk)
    dut.i_we.value = 0


async def _read(dut: Dut, address: int) -> int:
    """Lê um CSR.

    Parameters
    ----------
    dut : Dut
        O banco.
    address : int
        Endereço do CSR.

    Returns
    -------
    int
        O valor.
    """
    dut.i_addr.value = address
    await FallingEdge(dut.i_clk)
    check_equal(int(dut.o_known.value), 1, "address of the bank")
    return int(dut.o_rdata.value)


@cocotb.test()
async def test_the_bank_keeps_types_dmode_and_pending(dut: Dut) -> None:
    """tselect, dmode, tinfo, tcontrol e o disparo pendente."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for name in INPUTS:
        getattr(dut, name).value = 0
    dut.i_priv_m.value = 1
    dut.i_rst.value = 1
    await FallingEdge(dut.i_clk)
    await FallingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await _write(dut, TSELECT, 11)
    check_equal(await _read(dut, TSELECT), 0, "out of range is ignored")
    check_equal(await _read(dut, TINFO), 0x01008040, "mcontrol6")
    await _write(dut, TDATA1, EXECUTE_M | DMODE_DEBUG)
    check_equal(await _read(dut, TDATA1), EXECUTE_M, "no dmode from M")
    dut.i_mode.value = 1
    await _write(dut, TDATA1, EXECUTE_M | DMODE_DEBUG)
    dut.i_mode.value = 0
    await _write(dut, TDATA1, 0)
    await _write(dut, TDATA2, 0x100)
    check_equal(await _read(dut, TDATA2), 0, "reserved by the debugger")
    check_equal(await _read(dut, TDATA1), EXECUTE_M | DMODE_DEBUG)
    await _write(dut, TCONTROL, 8)
    dut.i_trap_take.value = 1
    await FallingEdge(dut.i_clk)
    dut.i_trap_take.value = 0
    check_equal(await _read(dut, TCONTROL), 0x80, "mte saved in mpte")
    dut.i_mret_take.value = 1
    await FallingEdge(dut.i_clk)
    dut.i_mret_take.value = 0
    check_equal(await _read(dut, TCONTROL) & 8, 8, "mret restores")
    await _write(dut, TSELECT, ICOUNT)
    await _write(dut, TDATA1, ICOUNT_ONE)
    check_equal(int(dut.o_pending.value), 0)
    dut.i_step_done.value = 1
    await FallingEdge(dut.i_clk)
    dut.i_step_done.value = 0
    check_equal(int(dut.o_pending.value), 1, "count reached zero")
    dut.i_pend_taken.value = 1
    await FallingEdge(dut.i_clk)
    dut.i_pend_taken.value = 0
    check_equal(int(dut.o_pending.value), 0)
