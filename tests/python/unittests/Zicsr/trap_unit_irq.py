"""Testes de interrupção do trap_unit.

trap_unit com uma interrupção a tomar: ela vence qualquer exceção
síncrona e o MRET da instrução em EX, grava a própria causa com mtval
zero, só vale com instrução válida e pipeline andando, e não aborta
FENCE.I, que redireciona o pipeline para a instrução seguinte.
"""

from collections.abc import Awaitable, Callable

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zicsr.trap_unit import (
    CAUSE_BREAKPOINT,
    CAUSE_ECALL,
    CAUSE_ILLEGAL,
    OP_ALU,
    OP_LOAD,
    OP_STORE,
    probe,
    system,
)

CAUSES = (0x80000003, 0x80000007, 0x8000000B)
OP_MISC_MEM, FUNCT3_FENCE_I = 0b0001111, 0b001

type Probe = Callable[..., Awaitable[tuple[int, int, int, int]]]


async def irq(
    dut: Dut, cause: int, call: Probe, *args: int, **kw: int
) -> tuple[tuple[int, int, int, int], int]:
    """Chama a sonda com interrupção a tomar; devolve (saída, o_irq).

    Parameters
    ----------
    dut : Dut
        trap_unit sob teste.
    cause : int
        Causa da interrupção a tomar.
    call : callable
        Sonda a chamar.
    *args : tuple
        Argumentos posicionais da sonda.
    **kw : dict
        Argumentos nomeados da sonda.

    Returns
    -------
    tuple
        Saída da sonda e o valor de o_irq.
    """
    dut.i_irq_take.value = 1
    dut.i_irq_cause.value = cause
    got = await call(dut, *args, **kw)
    return got, int(dut.o_irq.value)


async def idle(dut: Dut) -> None:
    """Desliga a interrupção a tomar.

    Parameters
    ----------
    dut : Dut
        trap_unit sob teste.
    """
    dut.i_irq_take.value = 0
    dut.i_irq_cause.value = 0
    await Timer(1, unit="ns")


@cocotb.test()
async def test_irq_on_a_plain_instruction(dut: Dut) -> None:
    """Verifica a tomada sobre uma instrução comum, com a causa dada."""
    for cause in CAUSES:
        got, flag = await irq(dut, cause, probe, OP_ALU)
        check_equal((got, flag), ((1, 0, cause, 0), 1))
    await idle(dut)
    got = await probe(dut, OP_ALU)
    check_equal((got[:2], int(dut.o_irq.value)), ((0, 0), 0))


@cocotb.test()
async def test_irq_wins_over_every_synchronous_exception(
    dut: Dut,
) -> None:
    """Verifica a interrupção sobre ecall, ebreak, ilegal e acessos."""
    cause = CAUSES[1]
    cases: tuple[tuple[Probe, tuple[int, ...], dict[str, int]], ...] = (
        (system, (0x000,), {}),
        (system, (0x001,), {}),
        (system, (0x102,), {}),
        (probe, (OP_ALU,), {"illegal": 1}),
        (probe, (OP_LOAD, 0b010), {"ea": 1}),
        (probe, (OP_STORE, 0b001), {"ea": 1}),
        (probe, (OP_ALU,), {"cf_taken": 1, "cf_target": 2}),
    )
    for call, args, kw in cases:
        got, flag = await irq(dut, cause, call, *args, **kw)
        check_equal((got, flag), ((1, 0, cause, 0), 1), (args, kw))


@cocotb.test()
async def test_irq_aborts_mret(dut: Dut) -> None:
    """Verifica que o MRET em EX não retorna quando há interrupção."""
    got, flag = await irq(dut, CAUSES[2], system, 0x302)
    check_equal((got, flag), ((1, 0, CAUSES[2], 0), 1))
    await idle(dut)
    got = await system(dut, 0x302)
    check_equal((got[:2], int(dut.o_irq.value)), ((0, 1), 0))


@cocotb.test()
async def test_irq_needs_a_valid_instruction_and_a_running_pipeline(
    dut: Dut,
) -> None:
    """Verifica que sem instrução válida ou sem avanço nada é tomado."""
    for kw in ({"valid": 0}, {"run": 0}):
        got, flag = await irq(dut, CAUSES[1], probe, OP_ALU, **kw)
        check_equal((got[:2], flag), ((0, 0), 0), kw)


@cocotb.test()
async def test_irq_does_not_abort_fence_i(dut: Dut) -> None:
    """Verifica que FENCE.I espera um ciclo e não é abortado."""
    got, flag = await irq(dut, CAUSES[1], probe, OP_MISC_MEM, FUNCT3_FENCE_I)
    check_equal((got[:2], flag), ((0, 0), 0))
    got, flag = await irq(dut, CAUSES[1], probe, OP_MISC_MEM, 0)
    check_equal((got[0], flag), (1, 1))


@cocotb.test()
async def test_synchronous_exceptions_are_unchanged_without_irq(
    dut: Dut,
) -> None:
    """Verifica as causas síncronas intactas sem interrupção."""
    await idle(dut)
    check_equal(await system(dut, 0x000), (1, 0, CAUSE_ECALL, 0))
    check_equal(await system(dut, 0x001), (1, 0, CAUSE_BREAKPOINT, 0))
    check_equal(await system(dut, 0x102), (1, 0, CAUSE_ILLEGAL, 0))
