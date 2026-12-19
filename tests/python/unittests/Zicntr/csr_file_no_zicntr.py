"""Testa o csr_file sem Zicntr.

mcycle, minstret e mcountinhibit são do modo máquina e continuam
existindo, os contadores de eventos leem zero e os espelhos somente
leitura faltam.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

RW, RS = 0b001, 0b010
MCOUNTINHIBIT, MCYCLE, MINSTRET, MCYCLEH, MINSTRETH = (
    0x320,
    0xB00,
    0xB02,
    0xB80,
    0xB82,
)
SHADOWS = (0xC00, 0xC01, 0xC02, 0xC80, 0xC81, 0xC82)
HPM_INDICES = range(3, 32)
# Faixas de mhpmevent, mhpmcounter e mhpmcounterh.
HPM_MACHINE = (0x320, 0xB00, 0xB80)
# Faixas de hpmcounter, hpmcounterh e mhpmeventh.
HPM_ABSENT = (0xC00, 0xC80, 0x720)


async def _reset(dut: Dut) -> None:
    """Inicia o clock, zera as entradas e aplica o reset."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_commit.value = 0
    dut.i_addr.value = 0
    dut.i_op.value = RS
    dut.i_wdata.value = 0
    dut.i_src_zero.value = 1
    dut.i_trap_take.value = 0
    dut.i_trap_early.value = 0
    dut.i_mret_take.value = 0
    dut.i_retire.value = 0
    dut.i_rst.value = 1
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    dut.i_rst.value = 0


async def _read(dut: Dut, addr: int) -> tuple[int, int]:
    """Lê o endereço sem efeito de escrita.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    addr : int
        Endereço do CSR.

    Returns
    -------
    tuple[int, int]
        O valor lido e o sinal de instrução ilegal.
    """
    dut.i_commit.value = 0
    dut.i_addr.value = addr
    dut.i_op.value = RS
    dut.i_src_zero.value = 1
    await Timer(1, unit="ns")
    return int(dut.o_rdata.value), int(dut.o_illegal.value)


async def _write(dut: Dut, addr: int, value: int) -> None:
    """Executa um CSRRW e confere que ele é legal."""
    dut.i_addr.value = addr
    dut.i_op.value = RW
    dut.i_wdata.value = value
    dut.i_src_zero.value = 0
    dut.i_commit.value = 1
    await Timer(1, unit="ns")
    check_equal(int(dut.o_illegal.value), 0, f"{addr:#x} write")
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    dut.i_commit.value = 0


@cocotb.test()
async def test_shadows_are_illegal(dut: Dut) -> None:
    """Verifica que cycle, time, instret e as metades altas faltam."""
    await _reset(dut)
    for addr in SHADOWS:
        value, illegal = await _read(dut, addr)
        check_equal(illegal, 1, f"{addr:#x} must be illegal without Zicntr")
        check_equal(value, 0, f"{addr:#x}")


@cocotb.test()
async def test_mcycle_counts_and_stops(dut: Dut) -> None:
    """Verifica a contagem, a escrita e a inibição de mcycle."""
    await _reset(dut)
    await _write(dut, MCYCLEH, 7)
    await _write(dut, MCYCLE, 100)
    check_equal(await _read(dut, MCYCLE), (100, 0))
    await RisingEdge(dut.i_clk)
    check_equal(await _read(dut, MCYCLE), (101, 0))
    check_equal(await _read(dut, MCYCLEH), (7, 0))
    await _write(dut, MCOUNTINHIBIT, 0xFFFFFFFF)
    check_equal(await _read(dut, MCOUNTINHIBIT), (0b101, 0))
    held = (await _read(dut, MCYCLE))[0]
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    check_equal(await _read(dut, MCYCLE), (held, 0))


@cocotb.test()
async def test_minstret_counts_retirements(dut: Dut) -> None:
    """Verifica que minstret soma as instruções retiradas."""
    await _reset(dut)
    await _write(dut, MINSTRETH, 3)
    await _write(dut, MINSTRET, 10)
    dut.i_retire.value = 1
    for _ in range(4):
        await RisingEdge(dut.i_clk)
    dut.i_retire.value = 0
    await RisingEdge(dut.i_clk)
    check_equal(await _read(dut, MINSTRET), (14, 0))
    check_equal(await _read(dut, MINSTRETH), (3, 0))


@cocotb.test()
async def test_event_counters_read_zero(dut: Dut) -> None:
    """Verifica os contadores de eventos fixos em zero."""
    await _reset(dut)
    for base in HPM_MACHINE:
        for index in HPM_INDICES:
            await _write(dut, base + index, 0xFFFFFFFF)
            check_equal(
                await _read(dut, base + index), (0, 0), f"{base + index:#x}"
            )
    for base in HPM_ABSENT:
        for index in HPM_INDICES:
            check_equal(
                (await _read(dut, base + index))[1], 1, f"{base + index:#x}"
            )
