"""Testes do csr_umode_bank, o estado de privilégio do modo U."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

MSTATUS, MCOUNTEREN = 0x300, 0x306
MPRV, TW = 1 << 17, 1 << 21
EVENTS = ("i_we", "i_trap_take", "i_mret_take", "i_nmi_take", "i_mnret_take")


async def _reset(dut: Dut) -> None:
    """Inicia o clock, zera as entradas e aplica o reset."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for port in ("i_addr", "i_wdata", "i_mnpp_m", *EVENTS):
        getattr(dut, port).value = 0
    dut.i_nmie.value = 1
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


async def _write(dut: Dut, addr: int, value: int) -> None:
    """Escreve um CSR."""
    dut.i_addr.value = addr
    dut.i_wdata.value = value
    await _pulse(dut, "i_we")


@cocotb.test()
async def test_mret_and_trap_move_the_mode(dut: Dut) -> None:
    """Verifica MRET para U, o trap de volta e a limpeza de MPRV."""
    await _reset(dut)
    await _write(dut, MSTATUS, MPRV | TW)
    check_equal(int(dut.o_priv_m.value), 1)
    check_equal(int(dut.o_data_priv_m.value), 0)
    dut.i_nmie.value = 0
    await Timer(1, unit="ns")
    check_equal(int(dut.o_data_priv_m.value), 1)
    dut.i_nmie.value = 1
    await _pulse(dut, "i_mret_take")
    check_equal(int(dut.o_priv_m.value), 0)
    check_equal(int(dut.o_mstatus.value), TW)
    await _pulse(dut, "i_trap_take")
    check_equal(int(dut.o_priv_m.value), 1)
    check_equal(int(dut.o_mstatus.value), TW)


@cocotb.test()
async def test_user_mode_is_denied(dut: Dut) -> None:
    """Verifica os CSRs de máquina e os contadores sem liberação."""
    await _reset(dut)
    await _write(dut, MCOUNTEREN, 1)
    await _pulse(dut, "i_mret_take")
    for addr, denied in (
        (MSTATUS, 1),
        (0xC00, 0),
        (0xC80, 0),
        (0xC01, 1),
        (0xC02, 1),
        (0x017, 0),
    ):
        dut.i_addr.value = addr
        await Timer(1, unit="ns")
        check_equal(int(dut.o_denied.value), denied)
