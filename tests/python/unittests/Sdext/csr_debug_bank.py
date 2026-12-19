"""Teste do banco de CSRs do modo de depuração."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zicsr.bank_support import (
    pulse,
    reset_bank,
    write_csr,
)

INPUTS = (
    "i_addr",
    "i_wdata",
    "i_we",
    "i_mode",
    "i_enter",
    "i_cause",
    "i_pc",
    "i_priv_m",
    "i_nmip",
    "i_data",
)
DCSR = 0x7B0
DPC = 0x7B1
DSCRATCH0 = 0x7B2
DSCRATCH1 = 0x7B3
DDATA0 = 0x7B4
# debugver 4, mprven e prv M.
DCSR_RESET = 0x40000013
ALL_ONES = 0xFFFFFFFF
# Sem ISA_U: ebreakm, step, mprven e prv fixo em M.
DCSR_WRITTEN = 0x40008017


async def _read(dut: Dut, addr: int) -> tuple[int, int]:
    """Lê um CSR.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    addr : int
        Endereço.

    Returns
    -------
    tuple of int
        o_known e o_rdata.
    """
    dut.i_addr.value = addr
    await Timer(1, unit="ns")
    return int(dut.o_known.value), int(dut.o_rdata.value)


@cocotb.test()
async def test_the_bank_exists_only_in_debug_mode(dut: Dut) -> None:
    """Fora do modo de depuração nenhum endereço é reconhecido."""
    await reset_bank(dut, INPUTS)
    for addr in range(DCSR, DDATA0 + 1):
        check_equal(await _read(dut, addr), (0, 0), hex(addr))
    dut.i_mode.value = 1
    check_equal(await _read(dut, DCSR), (1, DCSR_RESET))
    check_equal(await _read(dut, DDATA0 + 1), (0, 0))


@cocotb.test()
async def test_the_fields_and_the_entry(dut: Dut) -> None:
    """Campos graváveis, dpc alinhado e o estado gravado na entrada."""
    await reset_bank(dut, INPUTS)
    dut.i_mode.value = 1
    check_equal(await write_csr(dut, DCSR, ALL_ONES), DCSR_WRITTEN)
    check_equal(int(dut.o_step.value), 1)
    check_equal(int(dut.o_ebreakm.value), 1)
    check_equal(int(dut.o_ebreaku.value), 0)
    check_equal(await write_csr(dut, DPC, ALL_ONES), 0xFFFFFFFC)
    check_equal(await write_csr(dut, DSCRATCH0, 0x1234), 0x1234)
    check_equal(await write_csr(dut, DSCRATCH1, 0x5678), 0x5678)
    dut.i_pc.value = 0x102
    dut.i_cause.value = 3
    dut.i_priv_m.value = 1
    await pulse(dut, "i_enter")
    check_equal(await _read(dut, DPC), (1, 0x100))
    check_equal(await _read(dut, DCSR), (1, DCSR_WRITTEN | (3 << 6)))
    dut.i_nmip.value = 1
    check_equal(await _read(dut, DCSR), (1, DCSR_WRITTEN | (3 << 6) | 8))


@cocotb.test()
async def test_the_data_mirror(dut: Dut) -> None:
    """A leitura é a de data0 e a escrita pulsa para o Debug Module."""
    await reset_bank(dut, INPUTS)
    dut.i_mode.value = 1
    dut.i_data.value = 0xABCD0001
    check_equal(await _read(dut, DDATA0), (1, 0xABCD0001))
    dut.i_wdata.value = 0x77
    dut.i_we.value = 1
    await Timer(1, unit="ns")
    check_equal(int(dut.o_data_we.value), 1)
    check_equal(int(dut.o_data.value), 0x77)
