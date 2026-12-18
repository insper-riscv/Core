"""Testa dots_cut: o corte registrado ou repassado da matriz."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import Prng, check_equal
from tests.python.unittests.dut import Dut


def drive(dut: Dut, values: list[int]) -> None:
    """Escreve uma palavra em cada linha de entrada.

    Parameters
    ----------
    dut : Dut
        Corte sob teste.
    values : list[int]
        Uma palavra por linha.
    """
    for row, value in enumerate(values):
        dut.i_dots[row].value = value


def read(dut: Dut, rows: int) -> list[int]:
    """Lê as linhas de saída.

    Parameters
    ----------
    dut : Dut
        Corte sob teste.
    rows : int
        Linhas da matriz.

    Returns
    -------
    list[int]
        Uma palavra por linha.
    """
    return [int(dut.o_dots[row].value) for row in range(rows)]


@cocotb.test()
async def test_cut(dut: Dut) -> None:
    """Com registrador a matriz sai na borda; sem ele, na hora."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    rows, width = int(dut.rows.value), int(dut.width.value)
    registered = bool(dut.registered.value)
    dut.i_rst.value = 1
    drive(dut, [0] * rows)
    await RisingEdge(dut.i_clk)
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    dut.i_rst.value = 0
    rng = Prng(3)
    previous = [0] * rows
    for _ in range(10):
        values = [rng.getrandbits(width) for _ in range(rows)]
        drive(dut, values)
        await Timer(1, unit="ns")
        check_equal(read(dut, rows), previous if registered else values)
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        check_equal(read(dut, rows), values)
        previous = values
