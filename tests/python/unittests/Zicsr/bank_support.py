"""Apoio dos testes dos bancos de CSRs do modo U, da PMP e da Smrnmi."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.dut import Dut


async def reset_bank(dut: Dut, zeros: tuple[str, ...]) -> None:
    """Inicia o clock, zera as portas pedidas e aplica o reset.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    zeros : tuple of str
        Portas de entrada que começam em zero.
    """
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for port in zeros:
        getattr(dut, port).value = 0
    dut.i_rst.value = 1
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)


async def pulse(dut: Dut, port: str) -> None:
    """Liga uma entrada por um ciclo de clock.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    port : str
        Nome da porta de entrada.
    """
    getattr(dut, port).value = 1
    await RisingEdge(dut.i_clk)
    getattr(dut, port).value = 0
    await Timer(1, unit="ns")


async def write_csr(dut: Dut, addr: int, value: int) -> int:
    """Escreve um CSR e devolve o que o banco passa a ler.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    addr : int
        Endereço do CSR.
    value : int
        Valor escrito.

    Returns
    -------
    int
        Valor lido no mesmo endereço depois da escrita.
    """
    dut.i_addr.value = addr
    dut.i_wdata.value = value
    await pulse(dut, "i_we")
    return int(dut.o_rdata.value)
