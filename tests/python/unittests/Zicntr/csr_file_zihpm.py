"""Testes do csr_file com Zihpm e Zicntr.

Cobre a seleção de eventos, os espelhos e o mcountinhibit com quatro
contadores de evento.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.dut import Dut

RW, RS, RC = 0b001, 0b010, 0b011
MASK32 = 0xFFFFFFFF
MCYCLE, MINSTRET = 0xB00, 0xB02
MCOUNTINHIBIT = 0x320
MHPMEVENT = {n: 0x320 + n for n in (3, 4, 5, 6)}
MHPMCOUNTER = {n: 0xB00 + n for n in (3, 4, 5, 6)}
MHPMCOUNTERH = {n: 0xB80 + n for n in (3, 4, 5, 6)}
HPMCOUNTER = {n: 0xC00 + n for n in (3, 4, 5, 6)}
HPMCOUNTERH = {n: 0xC80 + n for n in (3, 4, 5, 6)}


async def reset(dut: Dut) -> None:
    """Inicia o relógio e aplica um reset.

    Parameters
    ----------
    dut
        Entidade sob teste.
    """
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_commit.value = 0
    dut.i_addr.value = MCYCLE
    dut.i_op.value = RS
    dut.i_wdata.value = 0
    dut.i_src_zero.value = 1
    dut.i_trap_take.value = 0
    dut.i_trap_early.value = 0
    dut.i_mret_take.value = 0
    dut.i_retire.value = 0
    dut.i_events.value = 0
    dut.i_rst.value = 1
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    dut.i_rst.value = 0


def _drive(
    dut: Dut, addr: int, op: int, wdata: int, src_zero: int | None
) -> None:
    """Apresenta uma instrução CSR nas entradas.

    Parameters
    ----------
    dut
        Entidade sob teste.
    addr : int
        Endereço do CSR.
    op : int
        Operação (RW, RS ou RC).
    wdata : int
        Dado de escrita.
    src_zero : int or None
        Indica fonte zero; se None, deriva de ``wdata``.
    """
    dut.i_addr.value = addr
    dut.i_op.value = op
    dut.i_wdata.value = wdata
    dut.i_src_zero.value = int(wdata == 0) if src_zero is None else src_zero


async def _step(dut: Dut, commit: int) -> tuple[int, int]:
    """Dá o clock na instrução apresentada e devolve (antigo, ilegal).

    O par é o que o núcleo mostra antes de a escrita valer.

    Parameters
    ----------
    dut
        Entidade sob teste.
    commit : int
        Valor do sinal de efetivação.

    Returns
    -------
    tuple[int, int]
        Valor lido e indicação de instrução ilegal.
    """
    dut.i_commit.value = commit
    await Timer(1, unit="ns")
    seen = int(dut.o_rdata.value), int(dut.o_illegal.value)
    await RisingEdge(dut.i_clk)
    dut.i_commit.value = 0
    await Timer(1, unit="ns")
    return seen


async def access(
    dut: Dut, addr: int, op: int, wdata: int = 0, src_zero: int | None = None
) -> tuple[int, int]:
    """Executa uma instrução CSR, efetivada.

    Parameters
    ----------
    dut
        Entidade sob teste.
    addr : int
        Endereço do CSR.
    op : int
        Operação (RW, RS ou RC).
    wdata : int
        Dado de escrita.
    src_zero : int or None
        Indica fonte zero; se None, deriva de ``wdata``.

    Returns
    -------
    tuple[int, int]
        Valor lido e indicação de instrução ilegal.
    """
    _drive(dut, addr, op, wdata, src_zero)
    return await _step(dut, 1)


async def read(dut: Dut, addr: int) -> int:
    """Lê um CSR sem alterá-lo.

    Parameters
    ----------
    dut
        Entidade sob teste.
    addr : int
        Endereço do CSR.

    Returns
    -------
    int
        O valor lido.
    """
    return (await access(dut, addr, RS, 0))[0]


async def write(dut: Dut, addr: int, value: int) -> tuple[int, int]:
    """Escreve um valor num CSR.

    Parameters
    ----------
    dut
        Entidade sob teste.
    addr : int
        Endereço do CSR.
    value : int
        Valor a escrever.

    Returns
    -------
    tuple[int, int]
        Valor lido e indicação de instrução ilegal.
    """
    return await access(dut, addr, RW, value, src_zero=0)


async def pulses(dut: Dut, code: int, count: int) -> None:
    """Levanta o evento `code` por `count` clocks consecutivos.

    Parameters
    ----------
    dut
        Entidade sob teste.
    code : int
        Código do evento.
    count : int
        Número de clocks.
    """
    dut.i_events.value = 1 << code
    for _ in range(count):
        await RisingEdge(dut.i_clk)
    dut.i_events.value = 0
    await Timer(1, unit="ns")


@cocotb.test()
async def test_a_counter_counts_only_its_event(dut: Dut) -> None:
    """Verifica que um contador conta só o seu evento."""
    await reset(dut)
    await write(dut, MHPMEVENT[3], 3)
    await write(dut, MHPMEVENT[4], 8)
    await pulses(dut, 3, 5)
    await pulses(dut, 8, 2)
    await pulses(dut, 1, 7)
    check_equal(await read(dut, MHPMCOUNTER[3]), 5)
    check_equal(await read(dut, MHPMCOUNTER[4]), 2)


@cocotb.test()
async def test_code_zero_and_codes_outside_the_table_count_nothing(
    dut: Dut,
) -> None:
    """Verifica que o código zero e os fora da tabela não contam."""
    await reset(dut)
    await write(dut, MHPMEVENT[3], 0)
    await write(dut, MHPMEVENT[4], 12)
    dut.i_events.value = (
        # cada evento da tabela de uma vez, nenhum código além dela
        0x1FE
    )
    for _ in range(6):
        await RisingEdge(dut.i_clk)
    dut.i_events.value = 0
    await Timer(1, unit="ns")
    check_equal(await read(dut, MHPMCOUNTER[3]), 0)
    check_equal(await read(dut, MHPMCOUNTER[4]), 0)


@cocotb.test()
async def test_the_event_selector_keeps_four_bits(
    dut: Dut,
) -> None:
    """Verifica que o seletor de evento guarda quatro bits."""
    await reset(dut)
    check_equal(await read(dut, MHPMEVENT[5]), 0)
    await write(dut, MHPMEVENT[5], 0xFFFFFFF5)
    check_equal(await read(dut, MHPMEVENT[5]), 5)


@cocotb.test()
async def test_the_mirrors_follow_and_are_read_only(
    dut: Dut,
) -> None:
    """Verifica que os espelhos acompanham e são só de leitura."""
    await reset(dut)
    await write(dut, MHPMEVENT[6], 1)
    await pulses(dut, 1, 4)
    check_equal(await read(dut, HPMCOUNTER[6]), 4)
    check_equal(await read(dut, MHPMCOUNTER[6]), 4)
    check_true(
        await read(dut, HPMCOUNTERH[6])
        == await read(dut, MHPMCOUNTERH[6])
        == 0
    )
    for addr in (HPMCOUNTER[6], HPMCOUNTERH[6]):
        check_equal(
            (await access(dut, addr, RW, 0x1234, src_zero=0))[1], 1, hex(addr)
        )
        check_equal(
            (await access(dut, addr, RS, 0))[1],
            0,
            "a read-only access does not trap",
        )


@cocotb.test()
async def test_the_counter_is_writable_and_carries_into_the_high_half(
    dut: Dut,
) -> None:
    """Verifica contador gravável com vai-um para a metade alta."""
    await reset(dut)
    await write(dut, MHPMEVENT[3], 2)
    await write(dut, MHPMCOUNTER[3], 0xFFFFFFFE)
    await pulses(dut, 2, 3)
    # um clock sem o evento, para o vai-um valer
    await pulses(dut, 0, 1)
    check_equal(await read(dut, MHPMCOUNTER[3]), 1)
    check_equal(await read(dut, MHPMCOUNTERH[3]), 1)
    await write(dut, MHPMCOUNTERH[3], 0xAB)
    check_equal(await read(dut, MHPMCOUNTERH[3]), 0xAB)


@cocotb.test()
async def test_indices_past_the_real_counters_read_zero(
    dut: Dut,
) -> None:
    """Verifica que índices além dos contadores reais leem zero.

    Os 29 endereços existem, então um índice além dos quatro contadores
    reais lê zero e ignora a escrita sem exceção; um espelho continua
    só de leitura.
    """
    await reset(dut)
    for index in (7, 8, 17, 31):
        for base in (0x320, 0xB00, 0xB80, 0xC00, 0xC80):
            addr = base + index
            check_equal(await access(dut, addr, RS, 0), (0, 0), hex(addr))
        for base in (0x320, 0xB00, 0xB80):
            addr = base + index
            check_equal((await write(dut, addr, MASK32))[1], 0, hex(addr))
            check_equal(await read(dut, addr), 0, hex(addr))
        for base in (0xC00, 0xC80):
            addr = base + index
            check_equal((await write(dut, addr, 1))[1], 1, hex(addr))


@cocotb.test()
async def test_addresses_the_chapter_does_not_define_are_illegal(
    dut: Dut,
) -> None:
    """Verifica que endereços não definidos são ilegais."""
    await reset(dut)
    for addr in (0x321, 0x322, 0xB01, 0xB81, 0x3A0, 0x345):
        check_equal((await access(dut, addr, RS, 0))[1], 1, hex(addr))


@cocotb.test()
async def test_mcountinhibit_stops_one_counter_and_only_that_one(
    dut: Dut,
) -> None:
    """Verifica que mcountinhibit para um contador e só ele."""
    await reset(dut)
    await write(dut, MHPMEVENT[3], 3)
    await write(dut, MHPMEVENT[4], 3)
    await write(dut, MCOUNTINHIBIT, 1 << 3)
    await pulses(dut, 3, 6)
    check_equal(await read(dut, MHPMCOUNTER[3]), 0, "inhibited")
    check_equal(await read(dut, MHPMCOUNTER[4]), 6, "not inhibited")
    await write(dut, MCOUNTINHIBIT, 0)
    await pulses(dut, 3, 2)
    check_equal(
        await read(dut, MHPMCOUNTER[3]), 2, "counts again once the bit clears"
    )
    check_equal(await read(dut, MHPMCOUNTER[4]), 8)


@cocotb.test()
async def test_mcountinhibit_stops_mcycle_and_minstret(
    dut: Dut,
) -> None:
    """Verifica que mcountinhibit para mcycle e minstret."""
    await reset(dut)
    await write(dut, MCOUNTINHIBIT, (1 << 0) | (1 << 2))
    first = await read(dut, MCYCLE)
    for _ in range(8):
        await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    check_equal(await read(dut, MCYCLE), first, "mcycle holds while inhibited")
    dut.i_retire.value = 1
    for _ in range(4):
        await RisingEdge(dut.i_clk)
    dut.i_retire.value = 0
    await Timer(1, unit="ns")
    check_equal(await read(dut, MINSTRET), 0, "minstret holds while inhibited")
    await write(dut, MCOUNTINHIBIT, 0)
    for _ in range(5):
        await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    check_true(await read(dut, MCYCLE) > first, "mcycle counts again")


@cocotb.test()
async def test_mcountinhibit_reserved_bits_read_zero_and_counter_writable(
    dut: Dut,
) -> None:
    """Verifica mcountinhibit com reservados e contador gravável.

    Os bits reservados leem zero e o contador continua gravável.
    """
    await reset(dut)
    await write(dut, MCOUNTINHIBIT, 0xFFFFFFFF)
    # o bit 1 (time) e os bits além dos quatro contadores são reservados
    check_equal(await read(dut, MCOUNTINHIBIT), 0b1111101)
    await write(dut, MHPMCOUNTER[3], 0x55)
    check_equal(
        await read(dut, MHPMCOUNTER[3]),
        0x55,
        "an inhibited counter accepts a write",
    )


@cocotb.test()
async def test_a_trap_does_not_change_the_counters(
    dut: Dut,
) -> None:
    """Verifica que uma exceção não altera os contadores."""
    await reset(dut)
    await write(dut, MHPMEVENT[3], 3)
    await pulses(dut, 3, 3)
    dut.i_trap_take.value = 1
    dut.i_trap_early.value = 1
    dut.i_trap_cause.value = 4
    await RisingEdge(dut.i_clk)
    dut.i_trap_take.value = 0
    dut.i_trap_early.value = 0
    await Timer(1, unit="ns")
    check_equal(await read(dut, MHPMCOUNTER[3]), 3)
