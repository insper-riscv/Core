"""Testes do bitmanip_ex.

As operações rápidas dão o resultado no mesmo ciclo e as lentas esperam
um ciclo, em que o_wait sobe e o resultado ainda não aparece; no ciclo
seguinte o resultado sai e a espera cai. Uma instrução que a exceção do
estágio MEM descarta não espera, e a espera feita fica de pé enquanto o
pipeline está retido por outro motivo.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal, pseudo_random
from tests.python.unittests.dut import Dut
from tests.python.utils.bitmanip import BY_NAME, INSTRUCTIONS
from tests.python.utils.bitmanip_checks import SLOW, drive

PAIRS = 12


async def _start(dut: Dut) -> None:
    """Reseta o módulo com o clock rodando.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    """
    dut.i_valid.value = 0
    dut.i_discard.value = 0
    dut.i_run.value = 1
    dut.i_unit.value = 0
    dut.i_rst.value = 1
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0


async def _idle(dut: Dut) -> None:
    """Passa um ciclo sem instrução, o que apaga a espera feita."""
    dut.i_valid.value = 0
    dut.i_unit.value = 0
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")


@cocotb.test()
async def test_waits_only_the_slow_ones(dut: Dut) -> None:
    """Confere a espera e o resultado de cada instrução."""
    await _start(dut)
    values = pseudo_random(29, 3 * PAIRS, 32)
    for instr in INSTRUCTIONS:
        slow = instr.name in SLOW
        for i in range(PAIRS):
            operands = (values[3 * i], values[3 * i + 1], values[3 * i + 2])
            second = drive(dut, instr, operands)
            dut.i_valid.value = 1
            await Timer(1, unit="ns")
            want = instr.spec(operands[0], second)
            label = f"{instr.name} {operands[0]:#x} {second:#x}"
            check_equal(int(dut.o_wait.value), int(slow), label)
            if slow:
                check_equal(int(dut.o_result.value), 0, f"{label} early")
                await RisingEdge(dut.i_clk)
                await Timer(1, unit="ns")
                check_equal(int(dut.o_wait.value), 0, f"{label} after")
            check_equal(int(dut.o_result.value), want, label)
            await _idle(dut)


@cocotb.test()
async def test_a_discarded_instruction_does_not_wait(dut: Dut) -> None:
    """A exceção de MEM cancela a espera."""
    await _start(dut)
    drive(dut, BY_NAME["cpop"], (0xFFFF, 0, 0))
    dut.i_valid.value = 1
    dut.i_discard.value = 1
    await Timer(1, unit="ns")
    check_equal(int(dut.o_wait.value), 0, "discarded")


@cocotb.test()
async def test_the_wait_survives_a_stall(dut: Dut) -> None:
    """Com o pipeline retido por outro motivo, não espera de novo."""
    await _start(dut)
    instr = BY_NAME["clmul"]
    drive(dut, instr, (0x1234, 0x56, 0))
    dut.i_valid.value = 1
    await Timer(1, unit="ns")
    check_equal(int(dut.o_wait.value), 1, "first cycle")
    dut.i_run.value = 0
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    for cycle in range(3):
        check_equal(int(dut.o_wait.value), 0, f"stalled {cycle}")
        check_equal(int(dut.o_result.value), instr.spec(0x1234, 0x56), "kept")
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
    dut.i_run.value = 1
    await Timer(1, unit="ns")
    check_equal(int(dut.o_wait.value), 0, "released")
