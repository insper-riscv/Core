"""Apoio e testes comuns dos multiplicadores da extensão M.

booth_multiplier_rv32, dsp_multiplier_rv32 e tree_multiplier têm as
mesmas portas: operandos com sinal de data_width + 1 bits e o produto de
2 * data_width bits em duas metades. Cada módulo de teste importa daqui
as varreduras contra o produto de referência e diz a sua latência.
"""

from collections.abc import Sequence

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import Prng, check_equal
from tests.python.unittests.dut import Dut

TIMEOUT_CYCLES = 100
RANDOM_PAIRS = 300
EXHAUSTIVE_WIDTH = 5


def width_of(dut: Dut) -> int:
    """Devolve o data_width da unidade.

    Parameters
    ----------
    dut : Dut
        Multiplicador sob teste.

    Returns
    -------
    int
        Largura de cada operando da instrução.
    """
    return len(dut.i_multiplicand) - 1


def signed(value: int, bits: int) -> int:
    """Lê value como um inteiro com sinal de bits bits.

    Parameters
    ----------
    value : int
        Padrão de bits.
    bits : int
        Largura do padrão.

    Returns
    -------
    int
        Valor com sinal.
    """
    return value - (1 << bits) if value >> (bits - 1) else value


def extend(value: int, width: int, is_signed: bool) -> int:
    """Estende um operando de width bits em um bit, como o multdiv faz.

    Parameters
    ----------
    value : int
        Operando de width bits.
    width : int
        Largura do operando.
    is_signed : bool
        Verdadeiro quando a instrução lê o operando com sinal.

    Returns
    -------
    int
        Operando de width + 1 bits.
    """
    top = (value >> (width - 1)) & 1 if is_signed else 0
    return value | (top << width)


def edges(width: int) -> tuple[int, ...]:
    """Devolve os operandos de borda de width bits.

    Parameters
    ----------
    width : int
        Largura dos operandos.

    Returns
    -------
    tuple[int, ...]
        Zero, pequenos, extremos e padrões alternados.
    """
    mask = (1 << width) - 1
    top = 1 << (width - 1)
    return (
        0,
        1,
        2,
        3,
        top - 1,
        top,
        top + 1,
        mask - 1,
        mask,
        0x5555555555555555 & mask,
        0xAAAAAAAAAAAAAAAA & mask,
    )


async def reset(dut: Dut) -> None:
    """Inicia o clock e leva as entradas ao estado de reset.

    Parameters
    ----------
    dut : Dut
        Multiplicador sob teste.
    """
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_rst.value = 1
    dut.i_start.value = 0
    dut.i_abort.value = 0
    dut.i_multiplicand.value = 0
    dut.i_multiplier.value = 0
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)


async def multiply(dut: Dut, a: int, b: int) -> tuple[int, int]:
    """Multiplica dois operandos já estendidos.

    Parameters
    ----------
    dut : Dut
        Multiplicador sob teste.
    a : int
        Multiplicando de data_width + 1 bits.
    b : int
        Multiplicador de data_width + 1 bits.

    Returns
    -------
    tuple[int, int]
        Produto de 2 * data_width bits e latência em ciclos, do pulso
        de início até o done.

    Raises
    ------
    AssertionError
        Se o done não sobe dentro de TIMEOUT_CYCLES ciclos.
    """
    width = width_of(dut)
    dut.i_multiplicand.value = a
    dut.i_multiplier.value = b
    dut.i_start.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_start.value = 0
    for cycles in range(2, TIMEOUT_CYCLES):
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        if int(dut.o_done.value):
            product = (int(dut.o_result_hi.value) << width) | int(
                dut.o_result_lo.value
            )
            # um ciclo ocioso com start em zero libera a unidade
            await RisingEdge(dut.i_clk)
            return product, cycles
    raise AssertionError(f"no done after {TIMEOUT_CYCLES} cycles")


async def check(dut: Dut, pairs: Sequence[tuple[int, int]]) -> None:
    """Confere cada par nos quatro modos de sinal contra o produto.

    Parameters
    ----------
    dut : Dut
        Multiplicador sob teste.
    pairs : Sequence[tuple[int, int]]
        Operandos de data_width bits.
    """
    width = width_of(dut)
    for a, b in pairs:
        for a_signed, b_signed in ((1, 1), (1, 0), (0, 1), (0, 0)):
            left = extend(a, width, bool(a_signed))
            right = extend(b, width, bool(b_signed))
            product, _ = await multiply(dut, left, right)
            want = (signed(left, width + 1) * signed(right, width + 1)) % (
                1 << (2 * width)
            )
            check_equal(
                product,
                want,
                f"{a:#x} * {b:#x} (signed {a_signed}{b_signed}): got "
                f"{product:#x}, expected {want:#x}",
            )


async def check_latency(dut: Dut, latency: int) -> None:
    """Exige a mesma latência, a esperada, para quaisquer operandos.

    Parameters
    ----------
    dut : Dut
        Multiplicador sob teste.
    latency : int
        Ciclos esperados do pulso de início ao done.
    """
    mask = (1 << (width_of(dut) + 1)) - 1
    for a, b in ((0, 0), (mask, mask), (1, mask), (5, 7)):
        check_equal((await multiply(dut, a, b))[1], latency, f"{a:#x}*{b:#x}")
    cocotb.log.info("latency: %d cycles from start to done", latency)


@cocotb.test()
async def test_edge_operands(dut: Dut) -> None:
    """Verifica todo par de operandos de borda nos quatro modos."""
    await reset(dut)
    values = edges(width_of(dut))
    await check(dut, [(a, b) for a in values for b in values])


@cocotb.test()
async def test_random_operands(dut: Dut) -> None:
    """Verifica operandos aleatórios, ou todos numa largura pequena."""
    await reset(dut)
    width = width_of(dut)
    rng = Prng(1)
    if width <= EXHAUSTIVE_WIDTH:
        pairs = [(a, b) for a in range(1 << width) for b in range(1 << width)]
    else:
        pairs = [
            (rng.getrandbits(width), rng.getrandbits(width))
            for _ in range(RANDOM_PAIRS)
        ]
    await check(dut, pairs)


@cocotb.test()
async def test_abort_cancels_the_product(dut: Dut) -> None:
    """Verifica que o abort cancela o produto.

    Um pulso em i_abort durante o cálculo o interrompe: nenhum done
    segue, e o produto seguinte sai certo.
    """
    await reset(dut)
    dut.i_multiplicand.value = 6
    dut.i_multiplier.value = 7
    dut.i_start.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_start.value = 0
    dut.i_abort.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_abort.value = 0
    for _ in range(40):
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        check_equal(int(dut.o_done.value), 0, "done after an abort")
    await check(dut, [(3, 5), (1, 2)])
