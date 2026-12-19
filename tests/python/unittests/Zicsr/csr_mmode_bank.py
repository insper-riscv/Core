"""Testes do csr_mmode_bank, o banco de CSRs do modo máquina."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

MSTATUS, MISA, MSCRATCH, MEPC, MCAUSE = 0x300, 0x301, 0x340, 0x341, 0x342
OWN = (
    0x300,
    0x301,
    0x304,
    0x305,
    0x310,
    0x340,
    0x341,
    0x342,
    0x343,
    0x344,
    0xF11,
    0xF12,
    0xF13,
    0xF14,
    0xF15,
    # Sem Zihpm: mhpmevent, mhpmcounter e mhpmcounterh de índice 3 a 31.
    *(
        base + index
        for base in (0x320, 0xB00, 0xB80)
        for index in range(3, 32)
    ),
)


async def _reset(dut: Dut) -> None:
    """Inicia o clock, zera as entradas e aplica o reset."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for port in (
        dut.i_addr,
        dut.i_wdata,
        dut.i_we,
        dut.i_trap_take,
        dut.i_trap_early,
        dut.i_trap_cause,
        dut.i_trap_pc,
        dut.i_trap_tval,
        dut.i_mret_take,
        dut.i_irq_software,
        dut.i_irq_timer,
        dut.i_irq_external,
        dut.i_ovf_irq,
    ):
        port.value = 0
    dut.i_rst.value = 1
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)


async def _read(dut: Dut, addr: int) -> tuple[int, int]:
    """Devolve (reconhecido, valor lido) do endereço."""
    dut.i_addr.value = addr
    await Timer(1, unit="ns")
    return int(dut.o_known.value), int(dut.o_rdata.value)


@cocotb.test()
async def test_answers_only_its_addresses(dut: Dut) -> None:
    """Verifica os 4096 endereços e o zero fora do banco."""
    await _reset(dut)
    for addr in range(4096):
        known, value = await _read(dut, addr)
        check_equal(known, int(addr in OWN), f"{addr:#x}")
        if not known:
            check_equal(value, 0, f"{addr:#x}")


@cocotb.test()
async def test_write_and_trap(dut: Dut) -> None:
    """Verifica a escrita em mscratch e o que um trap grava."""
    await _reset(dut)
    dut.i_addr.value = MSCRATCH
    dut.i_wdata.value = 0x1234ABCD
    dut.i_we.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_we.value = 0
    check_equal(await _read(dut, MSCRATCH), (1, 0x1234ABCD))
    dut.i_trap_pc.value = 0x80
    dut.i_trap_cause.value = 2
    dut.i_trap_take.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_trap_take.value = 0
    await RisingEdge(dut.i_clk)
    check_equal(await _read(dut, MEPC), (1, 0x80))
    check_equal(await _read(dut, MCAUSE), (1, 2))
    check_equal(await _read(dut, MSTATUS), (1, 0x1800))
    check_equal((await _read(dut, MISA))[1] >> 30, 1)
