"""Testa o multiplicador de Booth do RV32.

booth_multiplier_rv32: o produto de 64 bits com sinal de dois operandos
de 32 bits, em 33 ciclos.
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


def _signed(value: int):
    return value - (1 << 32) if value >> 31 else value


async def multiply(dut: Dut, a: int, b: int) -> tuple[int, int, int]:
    """Executa uma multiplicação.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    a : int
        Multiplicando.
    b : int
        Multiplicador.

    Returns
    -------
    tuple[int, int, int]
        Palavra alta, palavra baixa e ciclos da borda de início até o
        done.

    Raises
    ------
    AssertionError
        Se o done não sobe dentro de TIMEOUT_CYCLES ciclos.
    """
    dut.i_multiplicand.value = a
    dut.i_multiplier.value = b
    dut.i_start.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_start.value = 0
    for cycles in range(1, TIMEOUT_CYCLES):
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        if int(dut.o_done.value):
            result = (
                int(dut.o_result_hi.value),
                int(dut.o_result_lo.value),
                cycles,
            )
            # um ciclo ocioso com start em zero libera a unidade para o
            # próximo produto
            await RisingEdge(dut.i_clk)
            return result
    raise AssertionError(f"no done after {TIMEOUT_CYCLES} cycles")


async def reset(dut: Dut) -> None:
    """Inicia o clock e leva as entradas ao estado de reset.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    """
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_rst.value = 1
    dut.i_start.value = 0
    dut.i_multiplicand.value = 0
    dut.i_multiplier.value = 0
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)


async def check(dut: Dut, pairs: Sequence[tuple[int, int]]) -> None:
    """Confere o produto de cada par contra o modelo.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    pairs : Sequence[tuple[int, int]]
        Pares de operandos.
    """
    for a, b in pairs:
        hi, lo, _ = await multiply(dut, a, b)
        product = (_signed(a) * _signed(b)) & ((1 << 64) - 1)
        check_equal(
            (hi, lo),
            (product >> 32, product & MASK),
            f"{a:#010x} * {b:#010x}: got hi={hi:#010x} lo={lo:#010x}, "
            f"expected hi={product >> 32:#010x} lo={product & MASK:#010x}",
        )


@cocotb.test()
async def test_edge_operands(dut: Dut) -> None:
    """Verifica operandos de borda.

    Todo par de operandos de borda (zero, um, os extremos, a fronteira
    do sinal).
    """
    await reset(dut)
    await check(dut, [(a, b) for a in EDGES for b in EDGES])


@cocotb.test()
async def test_random_operands(dut: Dut) -> None:
    """Verifica operandos aleatórios.

    A palavra alta é o produto com sinal e a baixa é o MUL simples.
    """
    await reset(dut)
    rng = Prng(1)
    await check(
        dut, [(rng.getrandbits(32), rng.getrandbits(32)) for _ in range(300)]
    )


@cocotb.test()
async def test_latency_is_constant(dut: Dut) -> None:
    """Verifica que a latência é constante.

    O done sobe após o mesmo número de ciclos, quaisquer que sejam os
    operandos.
    """
    await reset(dut)
    cycles = {
        (await multiply(dut, a, b))[2]
        for a, b in ((0, 0), (MASK, MASK), (0x80000000, 3), (5, 7))
    }
    check_equal(len(cycles), 1, f"latencies differ: {sorted(cycles)}")
