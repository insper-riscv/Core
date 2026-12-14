"""Testes do csr_counter_bank, o banco dos contadores do Zicntr."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

MCYCLE, MINSTRET, CYCLE = 0xB00, 0xB02, 0xC00
OWN = (
    0xB00,
    0xB02,
    0xB80,
    0xB82,
    0xC00,
    0xC01,
    0xC02,
    0xC80,
    0xC81,
    0xC82,
)


async def _reset(dut: Dut) -> None:
    """Inicia o clock, zera as entradas e aplica o reset."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for port in (
        dut.i_addr,
        dut.i_wdata,
        dut.i_we,
        dut.i_inhibit,
        dut.i_retire,
        dut.i_retire_cancel,
        dut.i_retire_hold,
        dut.i_mtime,
    ):
        port.value = 0
    dut.i_rst.value = 1
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)


async def _read(dut: Dut, addr: int) -> int:
    """Lê o endereço sem avançar o clock."""
    dut.i_addr.value = addr
    await Timer(1, unit="ns")
    return int(dut.o_rdata.value)


@cocotb.test()
async def test_answers_only_its_addresses(dut: Dut) -> None:
    """Verifica os 4096 endereços."""
    await _reset(dut)
    for addr in range(4096):
        dut.i_addr.value = addr
        await Timer(1, unit="ns")
        check_equal(int(dut.o_known.value), int(addr in OWN), f"{addr:#x}")


@cocotb.test()
async def test_cycle_counts_writes_and_inhibits(dut: Dut) -> None:
    """Verifica a contagem, a escrita e a inibição de mcycle."""
    await _reset(dut)
    dut.i_addr.value = MCYCLE
    dut.i_wdata.value = 100
    dut.i_we.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_we.value = 0
    check_equal(await _read(dut, CYCLE), 100)
    await RisingEdge(dut.i_clk)
    check_equal(await _read(dut, CYCLE), 101)
    dut.i_inhibit.value = 1
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    check_equal(await _read(dut, MCYCLE), 101)


async def _retire(dut: Dut, cancel: int) -> int:
    """Retira uma instrução, cancela ou não, e lê minstret."""
    await _reset(dut)
    dut.i_retire.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_retire.value = 0
    dut.i_retire_cancel.value = cancel
    await RisingEdge(dut.i_clk)
    dut.i_retire_cancel.value = 0
    return await _read(dut, MINSTRET)


@cocotb.test()
async def test_instret_counts_a_retire(dut: Dut) -> None:
    """Verifica a retirada contada."""
    check_equal(await _retire(dut, 0), 1)


@cocotb.test()
async def test_instret_drops_a_cancelled_retire(dut: Dut) -> None:
    """Verifica que a retirada cancelada não conta."""
    check_equal(await _retire(dut, 1), 0)
