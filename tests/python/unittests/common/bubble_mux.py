"""Testes de BubbleMux."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal, log_info
from tests.python.unittests.dut import Dut


@cocotb.test()
async def test_passthrough(dut: Dut) -> None:
    """Verifica a passagem direta dos sinais.

    i_sel='0': todos os sinais passam direto da entrada para a saída.
    """
    dut.i_sel.value = 0
    dut.i_we_reg.value = 1
    dut.i_we_dmem.value = 1
    dut.i_re_dmem.value = 1
    dut.i_en_dmem.value = 1
    await Timer(1, unit="ns")
    check_equal(int(dut.o_we_reg.value), 1)
    check_equal(int(dut.o_we_dmem.value), 1)
    check_equal(int(dut.o_re_dmem.value), 1)
    check_equal(int(dut.o_en_dmem.value), 1)
    log_info("test_passthrough: OK")


@cocotb.test()
async def test_bubble_zeros_all(dut: Dut) -> None:
    """Zera todos os sinais com i_sel='1'.

    Vale mesmo se as entradas estiverem em '1'.
    """
    dut.i_sel.value = 1
    dut.i_we_reg.value = 1
    dut.i_we_dmem.value = 1
    dut.i_re_dmem.value = 1
    dut.i_en_dmem.value = 1
    await Timer(1, unit="ns")
    check_equal(int(dut.o_we_reg.value), 0)
    check_equal(int(dut.o_we_dmem.value), 0)
    check_equal(int(dut.o_re_dmem.value), 0)
    check_equal(int(dut.o_en_dmem.value), 0)
    log_info("test_bubble_zeros_all: OK")


@cocotb.test()
async def test_toggle_sel(dut: Dut) -> None:
    """Verifica a alternância de i_sel.

    Alterna i_sel com entradas constantes em 1: deve seguir o i_sel.
    """
    dut.i_we_reg.value = 1
    dut.i_we_dmem.value = 1
    dut.i_re_dmem.value = 1
    dut.i_en_dmem.value = 1
    for sel in [0, 1, 0, 1]:
        dut.i_sel.value = sel
        await Timer(1, unit="ns")
        expected = 1 - sel
        check_equal(int(dut.o_we_reg.value), expected, f"sel={sel}")
    log_info("test_toggle_sel: OK")
