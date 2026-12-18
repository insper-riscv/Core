"""Testes do zcmt_sequencer.

Os 256 índices de cm.jt e cm.jalt conferem o endereço da entrada, o
jalr entregue e o valor de rs1, com a memória respondendo depois de
alguns ciclos. A sequência espera a instrução CSR mais antiga,
recomeça depois de um flush, e a busca negada vira falha sem ler a
memória.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal

TABLE = 0x1240
JALR = 0x67
FIRST_LINK = 32
INDICES = 256
FUNCT6_JUMP = 0b101000
QUADRANT = 0b10


def _jump(index: int) -> int:
    """Monte cm.jt ou cm.jalt com o índice dado.

    Parameters
    ----------
    index : int
        Índice de 0 a 255.

    Returns
    -------
    int
        Instrução de 16 bits.
    """
    return (FUNCT6_JUMP << 10) | (index << 2) | QUADRANT


async def _cycle(dut: Dut) -> None:
    """Avance um ciclo e deixe os sinais assentarem.

    Parameters
    ----------
    dut : Dut
        Sequenciador.
    """
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")


async def _start(dut: Dut) -> None:
    """Reseta o sequenciador com as entradas paradas.

    Parameters
    ----------
    dut : Dut
        Sequenciador.
    """
    for port in (
        "i_instr",
        "i_valid",
        "i_flush",
        "i_older_csr",
        "i_word",
        "i_word_ready",
        "i_denied",
    ):
        signal(dut, port).value = 0
    signal(dut, "i_accept").value = 1
    signal(dut, "i_jvt").value = TABLE
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    signal(dut, "i_rst").value = 1
    await _cycle(dut)
    signal(dut, "i_rst").value = 0


async def _run(dut: Dut, index: int, latency: int) -> None:
    """Execute um salto e confira o que o sequenciador entrega.

    Parameters
    ----------
    dut : Dut
        Sequenciador.
    index : int
        Índice do salto.
    latency : int
        Ciclos até a memória responder.
    """
    entry = 0x80000001 + 16 * index
    signal(dut, "i_instr").value = _jump(index)
    signal(dut, "i_valid").value = 1
    await Timer(1, unit="ns")
    check_equal(int(signal(dut, "o_active").value), 1)
    check_equal(int(signal(dut, "o_wait").value), 1)
    check_equal(int(signal(dut, "o_fetch").value), 0)
    await _cycle(dut)
    check_equal(int(signal(dut, "o_fetch").value), 1)
    check_equal(int(signal(dut, "o_addr").value), TABLE + 4 * index)
    await _cycle(dut)
    for _ in range(latency):
        check_equal(int(signal(dut, "o_wait").value), 1)
        await _cycle(dut)
    signal(dut, "i_word").value = entry
    signal(dut, "i_word_ready").value = 1
    await _cycle(dut)
    signal(dut, "i_word_ready").value = 0
    signal(dut, "i_word").value = 0
    rd = 1 if index >= FIRST_LINK else 0
    check_equal(int(signal(dut, "o_wait").value), 0)
    check_equal(int(signal(dut, "o_fault").value), 0)
    check_equal(int(signal(dut, "o_value").value), entry)
    check_equal(int(signal(dut, "o_instr").value), JALR | (rd << 7))
    await _cycle(dut)
    signal(dut, "i_valid").value = 0


@cocotb.test()
async def test_every_index(dut: Dut) -> None:
    """Os 256 índices, com latências diferentes.

    Parameters
    ----------
    dut : Dut
        Sequenciador.
    """
    await _start(dut)
    for index in range(INDICES):
        await _run(dut, index, index % 4)


@cocotb.test()
async def test_older_csr_and_flush(dut: Dut) -> None:
    """A sequência espera o CSR mais antigo e recomeça no flush.

    Parameters
    ----------
    dut : Dut
        Sequenciador.
    """
    await _start(dut)
    signal(dut, "i_instr").value = _jump(3)
    signal(dut, "i_valid").value = 1
    signal(dut, "i_older_csr").value = 1
    for _ in range(4):
        await _cycle(dut)
        check_equal(int(signal(dut, "o_fetch").value), 0)
        check_equal(int(signal(dut, "o_wait").value), 1)
    signal(dut, "i_older_csr").value = 0
    await _cycle(dut)
    check_equal(int(signal(dut, "o_fetch").value), 1)
    signal(dut, "i_flush").value = 1
    await _cycle(dut)
    signal(dut, "i_flush").value = 0
    check_equal(int(signal(dut, "o_fetch").value), 0)
    await _run(dut, 3, 1)


@cocotb.test()
async def test_denied_fetch_faults(dut: Dut) -> None:
    """A busca negada não lê a memória e entrega o endereço.

    Parameters
    ----------
    dut : Dut
        Sequenciador.
    """
    await _start(dut)
    signal(dut, "i_denied").value = 1
    signal(dut, "i_instr").value = _jump(40)
    signal(dut, "i_valid").value = 1
    await _cycle(dut)
    check_equal(int(signal(dut, "o_fetch").value), 0)
    await _cycle(dut)
    check_equal(int(signal(dut, "o_wait").value), 0)
    check_equal(int(signal(dut, "o_fault").value), 1)
    check_equal(int(signal(dut, "o_value").value), TABLE + 160)


@cocotb.test()
async def test_other_instructions_are_ignored(dut: Dut) -> None:
    """Só o funct6 101000 do quadrante 2 é salto por tabela.

    Parameters
    ----------
    dut : Dut
        Sequenciador.
    """
    await _start(dut)
    signal(dut, "i_valid").value = 1
    for high in range(64):
        for quadrant in range(4):
            signal(dut, "i_instr").value = (high << 10) | quadrant
            await Timer(1, unit="ns")
            want = int(high == FUNCT6_JUMP and quadrant == QUADRANT)
            check_equal(int(signal(dut, "o_active").value), want)
