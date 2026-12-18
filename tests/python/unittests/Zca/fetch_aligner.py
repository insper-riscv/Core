"""Testes do fetch_aligner.

Um fluxo de instruções de 16 e 32 bits, com saltos, falhas da memória
e paradas, é buscado pelo alinhador de uma memória de palavras, com um
modelo do PC. Cada instrução entregue é comparada com as meias palavras
da memória.
"""

import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.dut import Dut, signal

SEED = 0xA11
HALVES = 512
LIMIT = 2 * HALVES - 8
CYCLES = 20000


def _word(halves: list[int], addr: int) -> int:
    """Devolva a palavra de 32 bits no endereço alinhado de ``addr``.

    Parameters
    ----------
    halves : list[int]
        Memória em meias palavras.
    addr : int
        Endereço em bytes.

    Returns
    -------
    int
        Palavra little endian.
    """
    index = (addr // 4 * 2) % HALVES
    return halves[index] | (halves[index + 1] << 16)


def _instruction(halves: list[int], pc: int) -> tuple[int, int]:
    """Devolva a instrução que começa em ``pc`` e o seu tamanho.

    Parameters
    ----------
    halves : list[int]
        Memória em meias palavras.
    pc : int
        Endereço múltiplo de 2.

    Returns
    -------
    tuple[int, int]
        Palavra (só os bits válidos) e tamanho em bytes.
    """
    low = halves[(pc // 2) % HALVES]
    if low & 3 != 3:
        return low, 2
    return low | (halves[(pc // 2 + 1) % HALVES] << 16), 4


async def _start(dut: Dut) -> list[int]:
    """Rode o clock, aplique o reset e sorteie a memória.

    Parameters
    ----------
    dut : Dut
        Topo ``fetch_aligner``.

    Returns
    -------
    list[int]
        Meias palavras da memória.
    """
    for name in (
        "i_word",
        "i_beyond",
        "i_wait",
        "i_advance",
        "i_kill",
        "i_pc",
    ):
        signal(dut, name).value = 0
    signal(dut, "i_pc4").value = 4
    signal(dut, "i_rst").value = 1
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    signal(dut, "i_rst").value = 0
    rng = random.Random(SEED)
    return [rng.getrandbits(16) for _ in range(HALVES)]


async def _fetch(dut: Dut, halves: list[int], pc: int, wait: bool) -> bool:
    """Apresente o PC e a palavra pedida; devolva se a espera vale.

    Parameters
    ----------
    dut : Dut
        Topo ``fetch_aligner``.
    halves : list[int]
        Memória.
    pc : int
        Endereço da instrução.
    wait : bool
        A memória não responde, se a instrução precisar dela.

    Returns
    -------
    bool
        Espera aplicada.
    """
    signal(dut, "i_pc").value = pc
    signal(dut, "i_pc4").value = pc + 4
    await Timer(1, unit="ns")
    addr = int(signal(dut, "o_fetch_addr").value)
    check_equal(addr % 4, 0, "endereço de palavra")
    waits = wait and int(signal(dut, "o_needs_word").value) == 1
    signal(dut, "i_word").value = 0x5A5A5A5A if waits else _word(halves, addr)
    signal(dut, "i_wait").value = int(waits)
    await Timer(1, unit="ns")
    return waits


def _check(dut: Dut, halves: list[int], pc: int) -> int:
    """Compare a instrução entregue com a memória e devolva o tamanho.

    Parameters
    ----------
    dut : Dut
        Topo ``fetch_aligner``.
    halves : list[int]
        Memória.
    pc : int
        Endereço da instrução.

    Returns
    -------
    int
        Tamanho em bytes.
    """
    word, size = _instruction(halves, pc)
    got = int(signal(dut, "o_instr").value)
    check_equal(got & ((1 << (8 * size)) - 1), word, f"instrução em {pc:#x}")
    check_equal(
        int(signal(dut, "o_half").value), int(size == 2), f"tamanho em {pc:#x}"
    )
    return size


async def _move(
    dut: Dut,
    rng: random.Random,
    pc: int,
    size: int,
    flags: tuple[bool, bool, bool],
) -> int:
    """Devolva o PC do ciclo seguinte e aplique o descarte que ele pede.

    Parameters
    ----------
    dut : Dut
        Topo ``fetch_aligner``.
    rng : random.Random
        Gerador dos saltos.
    pc : int
        PC do ciclo que acabou.
    size : int
        Tamanho da instrução entregue, zero se nenhuma foi.
    flags : tuple[bool, bool, bool]
        O PC podia avançar, houve redirecionamento e a memória não
        respondeu.

    Returns
    -------
    int
        Novo PC.
    """
    advance, kill, wait = flags
    if kill or (advance and size and pc + size >= LIMIT):
        pc = rng.randrange(0, LIMIT, 2)
        signal(dut, "i_kill").value = 1
    elif advance and wait:
        # o PC segue especulativo e a repetição volta à instrução,
        # descartando o registrador
        signal(dut, "i_kill").value = 1
    else:
        return pc + size if advance else pc
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    return pc


@cocotb.test()
async def follows_a_random_stream(dut: Dut) -> None:
    """Compare cada instrução entregue com a memória.

    Parameters
    ----------
    dut : Dut
        Topo ``fetch_aligner``.
    """
    halves = await _start(dut)
    rng = random.Random(SEED + 1)
    pc = delivered = bubbles = 0
    for _ in range(CYCLES):
        advance = rng.random() < 0.8
        kill = rng.random() < 0.08
        signal(dut, "i_advance").value = int(advance)
        signal(dut, "i_kill").value = int(kill)
        wait = await _fetch(dut, halves, pc, rng.random() < 0.1)
        partial = int(signal(dut, "o_partial").value)
        size = 0
        if not wait and not partial:
            size = _check(dut, halves, pc)
            delivered += 1
        bubbles += partial
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        pc = await _move(dut, rng, pc, size, (advance, kill, wait))
    check_true(delivered > CYCLES // 4, delivered)
    check_true(bubbles > 0, bubbles)


@cocotb.test()
async def sequential_code_has_no_bubble(dut: Dut) -> None:
    """Código sequencial sai uma instrução por ciclo, mesmo partido.

    Parameters
    ----------
    dut : Dut
        Topo ``fetch_aligner``.
    """
    halves = await _start(dut)
    pc = 0
    signal(dut, "i_advance").value = 1
    while pc < LIMIT:
        await _fetch(dut, halves, pc, False)
        check_equal(
            int(signal(dut, "o_partial").value), 0, f"bolha em {pc:#x}"
        )
        size = _check(dut, halves, pc)
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        pc += size
