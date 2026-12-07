"""Testes de tick_divider: um pulso a cada tick_cycles clocks."""

import itertools

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.dut import Dut


async def start(dut: Dut) -> None:
    """Liga o clock e aplica reset.

    Parameters
    ----------
    dut : Dut
        Instância sob teste.
    """
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_rst.value = 1
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    dut.i_rst.value = 0


@cocotb.test()
async def test_one_tick_every_period(dut: Dut) -> None:
    """Verifica um tick a cada período."""
    await start(dut)
    period = int(dut.tick_cycles.value)
    ticks: list[int] = []
    for _cycle in range(period * 5):
        ticks.append(int(dut.o_tick.value))
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
    check_equal(sum(ticks), 5)
    spots = [i for i, t in enumerate(ticks) if t]
    check_true(
        all(b - a == period for a, b in itertools.pairwise(spots)), spots
    )


@cocotb.test()
async def test_reset_restarts_the_count(dut: Dut) -> None:
    """Verifica que o reset reinicia a contagem."""
    await start(dut)
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 1
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    dut.i_rst.value = 0
    period = int(dut.tick_cycles.value)
    seen: list[int] = []
    for _ in range(period):
        seen.append(int(dut.o_tick.value))
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
    check_equal(seen, [0] * (period - 1) + [1])
