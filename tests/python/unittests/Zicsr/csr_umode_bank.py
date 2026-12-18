"""Testes do csr_umode_bank, o estado de privilégio do modo U."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zicsr.bank_support import (
    pulse,
    reset_bank,
    write_csr,
)

MSTATUS, MCOUNTEREN = 0x300, 0x306
MPRV, TW = 1 << 17, 1 << 21
EVENTS = ("i_we", "i_trap_take", "i_mret_take", "i_nmi_take", "i_mnret_take")


async def _reset(dut: Dut) -> None:
    """Zera as entradas e aplica o reset."""
    await reset_bank(dut, ("i_addr", "i_wdata", "i_mnpp_m", *EVENTS))
    dut.i_nmie.value = 1


async def _write(dut: Dut, addr: int, value: int) -> None:
    """Escreve um CSR."""
    await write_csr(dut, addr, value)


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
    await pulse(dut, "i_mret_take")
    check_equal(int(dut.o_priv_m.value), 0)
    check_equal(int(dut.o_mstatus.value), TW)
    await pulse(dut, "i_trap_take")
    check_equal(int(dut.o_priv_m.value), 1)
    check_equal(int(dut.o_mstatus.value), TW)


@cocotb.test()
async def test_user_mode_is_denied(dut: Dut) -> None:
    """Verifica os CSRs de máquina e os contadores sem liberação."""
    await _reset(dut)
    await _write(dut, MCOUNTEREN, 1)
    await pulse(dut, "i_mret_take")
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
