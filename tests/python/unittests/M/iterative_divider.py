"""Testes do módulo iterative_divider, radix 2 e 4.

DIV, DIVU, REM e REMU como a ISA RISC-V os define, e a latência, que
depende só dos bits significativos do módulo do dividendo.
"""

from collections.abc import Sequence

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import Prng, check_equal
from tests.python.unittests.dut import Dut

MASK = 0xFFFFFFFF
EDGES = (
    0,
    1,
    2,
    3,
    0x7FFFFFFF,
    0x80000000,
    0x80000001,
    0xFFFFFFFE,
    0xFFFFFFFF,
)
TIMEOUT_CYCLES = 100
LATENCY = [0]
SPECIAL_LATENCY = 3
BASE_LATENCY = 4


def _signed(value: int):
    return value - (1 << 32) if value >> 31 else value


def expected(dividend: int, divisor: int, unsigned: bool) -> tuple[int, int]:
    """Calcula quociente e resto da ISA, como padrões de 32 bits.

    Parameters
    ----------
    dividend : int
        Dividendo, como padrão de 32 bits.
    divisor : int
        Divisor, como padrão de 32 bits.
    unsigned : bool
        Verdadeiro para DIVU/REMU, falso para DIV/REM.

    Returns
    -------
    tuple[int, int]
        Quociente e resto esperados.
    """
    if divisor == 0:
        return MASK, dividend
    if unsigned:
        return dividend // divisor, dividend % divisor
    a, b = _signed(dividend), _signed(divisor)
    if a == -(1 << 31) and b == -1:
        return 0x80000000, 0
    quotient = abs(a) // abs(b)
    if (a < 0) != (b < 0):
        quotient = -quotient
    return quotient & MASK, (a - quotient * b) & MASK


async def divide(
    dut: Dut, dividend: int, divisor: int, unsigned: bool
) -> tuple[int, int]:
    """Executa uma divisão e espera o fim.

    Devolve (quociente, resto) quando ``o_done`` sobe.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    dividend : int
        Dividendo aplicado em ``i_dividend``.
    divisor : int
        Divisor aplicado em ``i_divisor``.
    unsigned : bool
        Verdadeiro para divisão sem sinal.

    Returns
    -------
    tuple[int, int]
        Quociente e resto lidos das saídas. A latência, do pulso de
        início ao done, fica em ``LATENCY``.

    Raises
    ------
    AssertionError
        Se ``o_done`` não subir em ``TIMEOUT_CYCLES`` ciclos.
    """
    dut.i_dividend.value = dividend
    dut.i_divisor.value = divisor
    dut.i_is_unsigned.value = int(unsigned)
    dut.i_start.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_start.value = 0
    for cycles in range(2, TIMEOUT_CYCLES):
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        if int(dut.o_done.value):
            LATENCY[0] = cycles
            result = int(dut.o_quotient.value), int(dut.o_remainder.value)
            # um ciclo ocioso com start em zero libera a unidade para
            # a próxima divisão
            await RisingEdge(dut.i_clk)
            return result
    raise AssertionError(f"no done after {TIMEOUT_CYCLES} cycles")


async def _reset(dut: Dut) -> None:
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_rst.value = 1
    dut.i_start.value = 0
    dut.i_is_unsigned.value = 0
    dut.i_dividend.value = 0
    dut.i_divisor.value = 1
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)


async def _check(
    dut: Dut, pairs: Sequence[tuple[int, int]], unsigned: bool
) -> None:
    for dividend, divisor in pairs:
        got = await divide(dut, dividend, divisor, unsigned)
        want = expected(dividend, divisor, unsigned)
        kind = "unsigned" if unsigned else "signed"
        check_equal(
            got,
            want,
            f"{kind} {dividend:#010x} / {divisor:#010x}: "
            f"got q={got[0]:#010x} r={got[1]:#010x}, want q={want[0]:#010x} "
            f"r={want[1]:#010x}",
        )


@cocotb.test()
async def test_unsigned_edges(dut: Dut) -> None:
    """Verifica os valores de borda sem sinal.

    DIVU e REMU em todo par de valores de borda, incluindo divisores
    acima de 2**31.
    """
    await _reset(dut)
    await _check(dut, [(a, b) for a in EDGES for b in EDGES], unsigned=True)


@cocotb.test()
async def test_signed_edges(dut: Dut) -> None:
    """Verifica os valores de borda com sinal.

    DIV e REM em todo par de valores de borda, incluindo -2**31 / -1 e
    x / 0.
    """
    await _reset(dut)
    await _check(dut, [(a, b) for a in EDGES for b in EDGES], unsigned=False)


@cocotb.test()
async def test_random(dut: Dut) -> None:
    """Verifica operandos aleatórios, nos dois modos."""
    await _reset(dut)
    rng = Prng(20261023)
    pairs = [(rng.getrandbits(32), rng.getrandbits(32)) for _ in range(60)]
    await _check(dut, pairs, unsigned=True)
    await _check(dut, pairs, unsigned=False)


def expected_latency(
    dividend: int, divisor: int, unsigned: bool, step: int
) -> int:
    """Calcula a latência esperada de uma divisão.

    Parameters
    ----------
    dividend : int
        Dividendo, como padrão de 32 bits.
    divisor : int
        Divisor, como padrão de 32 bits.
    unsigned : bool
        Verdadeiro para DIVU/REMU.
    step : int
        Bits do quociente por ciclo.

    Returns
    -------
    int
        Ciclos do pulso de início ao done.
    """
    overflow = not unsigned and (dividend, divisor) == (0x80000000, MASK)
    if divisor == 0 or overflow:
        return SPECIAL_LATENCY
    magnitude = dividend if unsigned else abs(_signed(dividend))
    return BASE_LATENCY + (magnitude.bit_length() + step - 1) // step


@cocotb.test()
async def test_latency_follows_the_dividend(dut: Dut) -> None:
    """Verifica a saída antecipada em todo número de bits."""
    await _reset(dut)
    step = int(dut.radix.value) // 2
    pairs = [(0, 3), (5, 0), (0x80000000, MASK)]
    for bits in range(1, 33):
        pairs += [((1 << bits) - 1, 3), (1 << (bits - 1), 7)]
    worst = 0
    for dividend, divisor in pairs:
        for unsigned in (False, True):
            await _check(dut, [(dividend, divisor)], unsigned)
            want = expected_latency(dividend, divisor, unsigned, step)
            check_equal(LATENCY[0], want, f"{dividend:#x}/{divisor:#x}")
            worst = max(worst, want)
    cocotb.log.info("worst latency: %d cycles", worst)
