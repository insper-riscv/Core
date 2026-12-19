"""Testes do csr_jvt_bank.

jvt guarda a base alinhada a 64 bytes, o modo lê zero e só o
endereço 0x017 lê e escreve.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal

ADDR_JVT = 0x017
ADDRESSES = 4096


@cocotb.test()
async def test_base_and_mode(dut: Dut) -> None:
    """Escreva todos os bits e leia a base sem o modo.

    Parameters
    ----------
    dut : Dut
        Banco do jvt.
    """
    signal(dut, "i_we").value = 0
    signal(dut, "i_addr").value = ADDR_JVT
    signal(dut, "i_wdata").value = 0
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    signal(dut, "i_rst").value = 1
    await RisingEdge(dut.i_clk)
    signal(dut, "i_rst").value = 0
    signal(dut, "i_we").value = 1
    signal(dut, "i_wdata").value = 0xFFFFFFFF
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    signal(dut, "i_we").value = 0
    check_equal(int(signal(dut, "o_rdata").value), 0xFFFFFFC0)
    check_equal(int(signal(dut, "o_jvt").value), 0xFFFFFFC0)
    signal(dut, "i_we").value = 1
    signal(dut, "i_wdata").value = 0
    for addr in range(ADDRESSES):
        if addr == ADDR_JVT:
            continue
        signal(dut, "i_addr").value = addr
        await Timer(1, unit="ns")
        check_equal(int(signal(dut, "o_known").value), 0)
        check_equal(int(signal(dut, "o_rdata").value), 0)
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    check_equal(int(signal(dut, "o_jvt").value), 0xFFFFFFC0)
