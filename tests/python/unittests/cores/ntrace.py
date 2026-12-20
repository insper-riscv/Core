"""Testes do codificador N-Trace com o núcleo.

Cada programa roda em BTM ou HTM com um conjunto de otimizações, e o
caminho que o ``riscv-tools trace decode`` reconstrói das mensagens tem
de ser o que o RVFI registrou.
"""

import os
from typing import Any

import cocotb

from tests.python.unittests.checks import check_true
from tests.python.unittests.cores.etrace import build_calls
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.cores.irq_common import run_sweep
from tests.python.unittests.cores.trace_retire import Program, build
from tests.python.unittests.dut import Dut
from tests.python.utils.trace_session import (
    BRANCH_MODE,
    DRAIN,
    HISTORY_MODE,
    TraceSession,
)

SEQUENTIAL_JUMP, IMPLICIT_RETURN = 1 << 2, 1 << 3
REPEATED_HISTORY, ALL_JUMPS, EXTEND_ADDRESS = 1 << 8, 1 << 9, 1 << 10
# Otimizações do registrador e a opção de decodificação de cada uma.
OPTIONS = (
    (SEQUENTIAL_JUMP, "sequential-jump"),
    (ALL_JUMPS, "all-jumps"),
    (EXTEND_ADDRESS, "extend-address"),
)
FEATURES = (
    0,
    SEQUENTIAL_JUMP,
    IMPLICIT_RETURN,
    REPEATED_HISTORY,
    ALL_JUMPS,
    EXTEND_ADDRESS,
    SEQUENTIAL_JUMP
    | IMPLICIT_RETURN
    | REPEATED_HISTORY
    | ALL_JUMPS
    | EXTEND_ADDRESS,
)
# O retorno implícito do config_pkg sob teste, como MODO:PILHA.
RETURN_MODE, RETURN_STACK = os.environ.get("TRACE_RETURN", "FULL:3").split(":")
PLATFORM = f"""\
core:
  parameters:
    DBG_TRACE: true
    DBG_TRACE_FORMAT: NTRACE
    DBG_TRACE_RETURN_MODE: {RETURN_MODE}
    DBG_TRACE_RETURN_STACK: {RETURN_STACK}
"""
# Sem retorno implícito o decodificador não usa a pilha.
PLAIN = """\
core:
  parameters:
    DBG_TRACE: true
    DBG_TRACE_FORMAT: NTRACE
"""


def _check(
    trace: TraceSession, records: list[dict[str, int]], features: int
) -> list[dict[str, Any]]:
    """Decodifica com as opções das otimizações e compara o caminho."""
    options = {name: "true" for bit, name in OPTIONS if features & bit}
    platform = PLATFORM if features & IMPLICIT_RETURN else PLAIN
    return trace.check_path(records, options, platform)


async def _trace(dut: Dut, prog: Program, features: int, mode: int) -> int:
    """Roda um programa, confere o caminho e devolve os bytes."""
    trace = TraceSession(dut, features, mode=mode)
    await run_program(
        dut, prog.words, max_cycles=20000, boot_fetch=True, drain=DRAIN
    )
    records = trace.finish()
    events = _check(trace, records, features)
    pcs = [event.get("pc") for event in events]
    check_true(prog.at["done"] in pcs, "o fim não está no trace")
    cocotb.log.info(
        "modo %#x, otimizações %#x: %d bytes",
        mode >> 4,
        features,
        len(trace.stream),
    )
    return len(trace.stream)


@cocotb.test()
async def test_calls_and_loops(dut: Dut) -> None:
    """Verifica laços e chamadas em BTM e HTM."""
    prog = build_calls()
    for mode in (BRANCH_MODE, HISTORY_MODE):
        sizes: dict[int, int] = {}
        for features in FEATURES:
            sizes[features] = await _trace(dut, prog, features, mode)
        check_true(
            sizes[IMPLICIT_RETURN] < sizes[0], f"retorno implícito: {sizes}"
        )


@cocotb.test()
async def test_traps(dut: Dut) -> None:
    """Verifica o programa dirigido, com exceções e ``mret``."""
    prog = build()
    for mode in (BRANCH_MODE, HISTORY_MODE):
        for features in (0, FEATURES[-1]):
            await _trace(dut, prog, features, mode)


@cocotb.test()
async def test_interrupts(dut: Dut) -> None:
    """Verifica o caminho sob interrupções em muitos instantes."""
    for mode in (BRANCH_MODE, HISTORY_MODE):
        for seed, gaps in (
            (0x1D2C3B4A, (8, 9, 14, 8, 22, 11)),
            (0x0BADF00D, (0, 1, 2, 0, 3, 1)),
        ):
            trace = TraceSession(dut, FEATURES[-1], mode=mode)
            await run_sweep(dut, 0, seed, gaps, drain=DRAIN)
            records = trace.finish()
            _check(trace, records, FEATURES[-1])
