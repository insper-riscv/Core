"""Testes do codificador E-Trace com o núcleo.

Cada programa roda com o trace ligado, num conjunto de modos opcionais.
O caminho que o ``riscv-tools trace decode`` reconstrói dos pacotes tem
de ser o que o RVFI registrou.
"""

from typing import Any

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.irq_common import (
    add,
    jal,
    jalr,
    lw,
    run_sweep,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    b_type,
    i_type,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.cores.trace_retire import (
    HANDLER,
    Program,
    build,
)
from tests.python.unittests.dut import Dut
from tests.python.utils.trace_session import (
    DRAIN,
    NO_ZCA,
    STALL_ENABLE,
    SYNC_16,
    TraceSession,
)

FULL_ADDRESS, IMPLICIT_EXCEPTION, SEQUENTIAL_JUMP = 1, 2, 4
IMPLICIT_RETURN, BRANCH_PREDICTION, JUMP_CACHE = 8, 16, 32
ALL_MODES = SEQUENTIAL_JUMP | IMPLICIT_RETURN | BRANCH_PREDICTION | JUMP_CACHE
MODES = (
    0,
    FULL_ADDRESS,
    SEQUENTIAL_JUMP,
    IMPLICIT_RETURN,
    BRANCH_PREDICTION,
    JUMP_CACHE,
    ALL_MODES,
)
STACK_TOP = 0x600
LOOPS = 40
STEADY = 100
DEPTH = 12
BEQ, BNE = 0, 1
# O destino lento aceita uma transferência a cada SLOW ciclos.
SLOW = 23


def build_calls() -> Program:
    """Monta laços, chamadas, recursão e saltos por registrador.

    Returns
    -------
    Program
        O programa.
    """
    function, recursive = 0x200, 0x240
    prog = Program()
    # Bases dos dados e da pilha, endereço da função e contador do laço.
    for word in (
        lui(7, DATA_BASE >> 12),
        addi(2, 7, STACK_TOP),
        addi(8, 0, function),
        addi(9, 0, LOOPS),
    ):
        prog.emit(word)
    loop = len(prog.words)
    prog.emit(jal(1, function - 4 * len(prog.words)))
    prog.emit(jalr(1, 8, 0))
    # auipc x5, 0 seguido do jalr que salta duas palavras à frente.
    prog.emit(0x00000297)
    prog.emit(jalr(1, 5, function - 4 * (len(prog.words) - 1)))
    prog.emit(i_type(0x13, 11, 7, 9, 1))
    prog.emit(b_type(BEQ, 11, 0, 8))
    prog.emit(addi(10, 10, 1))
    prog.emit(addi(9, 9, -1))
    prog.emit(b_type(BNE, 9, 0, 4 * (loop - len(prog.words))))
    # Um laço sempre tomado, para o preditor contar mais de 31 desvios.
    prog.emit(addi(9, 0, STEADY))
    prog.emit(addi(9, 9, -1))
    prog.emit(b_type(BNE, 9, 0, -4))
    prog.emit(addi(12, 0, DEPTH))
    prog.emit(jal(1, recursive - 4 * len(prog.words)))
    prog.emit(addi(13, 0, 1))
    prog.emit(sw(13, 7, DONE_ADDR - DATA_BASE), "done")
    prog.emit(jal_self())
    prog.words += [addi(0, 0, 0)] * (function // 4 - len(prog.words))
    prog.emit(add(10, 10, 9))
    prog.emit(jalr(0, 1, 0))
    prog.words += [addi(0, 0, 0)] * (recursive // 4 - len(prog.words))
    prog.emit(addi(2, 2, -8))
    prog.emit(sw(1, 2, 0))
    prog.emit(b_type(BEQ, 12, 0, 12))
    prog.emit(addi(12, 12, -1))
    prog.emit(jal(1, -16))
    prog.emit(lw(1, 2, 0))
    prog.emit(addi(2, 2, 8))
    prog.emit(jalr(0, 1, 0))
    return prog


async def _trace(
    dut: Dut, prog: Program, features: int, **session: Any
) -> tuple[list[dict[str, Any]], TraceSession]:
    """Roda um programa com o trace e confere o caminho."""
    trace = TraceSession(dut, features, **session)
    await run_program(
        dut, prog.words, max_cycles=20000, boot_fetch=True, drain=DRAIN
    )
    records = trace.finish()
    options = dict(NO_ZCA)
    if features & IMPLICIT_EXCEPTION:
        options["trap-vector"] = hex(HANDLER)
    events = trace.check_path(records, options)
    done = prog.at["done"]
    check_true(
        done in [event.get("pc") for event in events],
        "o fim do programa não está no trace",
    )
    cocotb.log.info(
        "modos %#x: %d bytes, %d eventos",
        features,
        len(trace.stream),
        len(events),
    )
    return events, trace


@cocotb.test()
async def test_calls_and_loops(dut: Dut) -> None:
    """Verifica o caminho de laços e chamadas em cada modo."""
    prog = build_calls()
    sizes: dict[int, int] = {}
    for features in MODES:
        _, trace = await _trace(dut, prog, features)
        sizes[features] = len(trace.stream)
    # Cada otimização encurta o trace deste programa.
    for features in (IMPLICIT_RETURN, BRANCH_PREDICTION, JUMP_CACHE):
        check_true(sizes[features] < sizes[0], f"modo {features:#x}: {sizes}")


@cocotb.test()
async def test_traps(dut: Dut) -> None:
    """Verifica o caminho e os traps do programa dirigido."""
    prog = build()
    modes = (0, IMPLICIT_EXCEPTION, ALL_MODES | IMPLICIT_EXCEPTION)
    for features in modes:
        events, _ = await _trace(dut, prog, features)
        traps: list[dict[str, Any]] = [e for e in events if "cause" in e]
        check_equal(len(traps), 5, f"traps decodificados: {traps}")


@cocotb.test()
async def test_interrupts(dut: Dut) -> None:
    """Verifica o caminho sob interrupções em muitos instantes."""
    for features in (0, ALL_MODES):
        for seed, gaps in (
            (0x1D2C3B4A, (8, 9, 14, 8, 22, 11)),
            (0x0BADF00D, (0, 1, 2, 0, 3, 1)),
        ):
            trace = TraceSession(dut, features)
            await run_sweep(dut, 0, seed, gaps, drain=DRAIN)
            records = trace.finish()
            trace.check_path(records, NO_ZCA)


@cocotb.test()
async def test_stall_keeps_every_packet(dut: Dut) -> None:
    """Verifica que, com o hart parado, um destino lento não perde."""

    def slow(cycle: int) -> bool:
        return cycle % SLOW == 0

    trace_events, trace = await _trace(
        dut,
        build_calls(),
        0,
        control=SYNC_16 | STALL_ENABLE,
        ready=slow,
    )
    check_true(trace.stalls > 0, "o codificador não parou o hart")
    check_true(
        not any("reason" in event for event in trace_events), "houve perda"
    )
