"""Testa mul_pipe_ctrl: a linha do tempo de um multiplicador."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut


async def _reset(dut: Dut) -> None:
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_rst.value = 1
    dut.i_start.value = 0
    dut.i_abort.value = 0
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")


async def _outputs(dut: Dut) -> tuple[int, int, int]:
    await Timer(1, unit="ns")
    return (
        int(dut.o_load.value),
        int(dut.o_busy.value),
        int(dut.o_done.value),
    )


@cocotb.test()
async def test_timeline(dut: Dut) -> None:
    """Carga em t0, ocupado até t0+stages e término em t0+stages+1."""
    await _reset(dut)
    stages = int(dut.stages.value)
    dut.i_start.value = 1
    check_equal(await _outputs(dut), (1, 1, 0), "t0")
    await RisingEdge(dut.i_clk)
    dut.i_start.value = 0
    for cycle in range(1, stages + 1):
        check_equal(await _outputs(dut), (0, 1, 0), cycle)
        await RisingEdge(dut.i_clk)
    check_equal(await _outputs(dut), (0, 0, 1), "done")
    await RisingEdge(dut.i_clk)
    check_equal(await _outputs(dut), (0, 0, 0), "after")


@cocotb.test()
async def test_abort_and_held_start(dut: Dut) -> None:
    """O abort cancela o término, e um início preso não recomeça."""
    await _reset(dut)
    stages = int(dut.stages.value)
    dut.i_start.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_start.value = 0
    dut.i_abort.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_abort.value = 0
    for _ in range(stages + 3):
        check_equal(await _outputs(dut), (0, 0, 0), "aborted")
        await RisingEdge(dut.i_clk)
    dut.i_start.value = 1
    seen = 0
    for _ in range(3 * stages + 6):
        seen += (await _outputs(dut))[2]
        await RisingEdge(dut.i_clk)
    check_equal(seen, 1, "a held start runs once")
