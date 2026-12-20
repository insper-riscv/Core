"""Testes de perda, filtro, tempo e contexto do codificador de trace.

Cada um roda o núcleo com o codificador (``trace_core_wrap``) e
decodifica
o que saiu com o ``riscv-tools trace decode``. O protocolo sai do
``TRACE_FORMAT`` do ambiente, ``ETRACE`` por padrão.
"""

import os
from typing import Any

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.etrace import build_calls
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.cores.ntrace import PLAIN
from tests.python.unittests.cores.trace_retire import Program
from tests.python.unittests.dut import Dut
from tests.python.utils.rvfi import Record
from tests.python.utils.trace_session import (
    BRANCH_MODE,
    DRAIN,
    HISTORY_MODE,
    NO_ZCA,
    SYNC_16,
    TraceSession,
    decode,
    elf_image,
)

NTRACE = os.environ.get("TRACE_FORMAT") == "NTRACE"
PROTOCOL = PLAIN if NTRACE else ""
# Opções do decodificador que acompanham o config_pkg: na E-Trace, os
# campos de tempo e de contexto que os pacotes levam.
OPTIONS = (
    {}
    if NTRACE
    else {
        **NO_ZCA,
        "time-width": os.environ.get("TRACE_TIME_BITS", "0"),
        "context-width": os.environ.get("TRACE_CONTEXT_BITS", "0"),
    }
)
# trTeContext de trTeControl, que liga o Ownership.
OWNERSHIP = 1 << 9
# Os TCODEs que o codificador tem de emitir: Ownership, DirectBranch,
# IndirectBranch, Error, ProgTraceSync, as duas versões Sync,
# ResourceFull, as duas com histórico, RepeatBranch e
# ProgTraceCorrelation.
TCODES = {2, 3, 4, 8, 9, 11, 12, 27, 28, 29, 30, 33}
# Byte de ociosidade e o MSEO que encerra uma mensagem.
IDLE_BYTE = 0xFF
MESSAGE_END = 3
# Ciclos em que o destino aceita só uma transferência a cada SLOW,
# o bastante para a fila transbordar no começo do programa.
SLOW_CYCLES = 1500
SLOW = 41
# Os dois bits baixos de uma instrução de 32 bits.
WIDE = 3
# Endereços de palavra dos registradores, em relação à base dele.
TE_INST_FILTERS = 0x00C // 4
TS_CONTROL = 0x040 // 4
FILTER_CONTROL = 0x400 // 4
COMPARATOR_CONTROL = 0x600 // 4
COMPARATOR_PRIMARY = COMPARATOR_CONTROL + 4
COMPARATOR_SECONDARY = COMPARATOR_CONTROL + 6
# trTsControl: ativo, contando, do núcleo e no pacote.
TIMESTAMP = 1 | 2 | (3 << 4) | (1 << 15)
# Filtro ligado, pelo comparador 0.
MATCH_FIRST = 1 | (1 << 4)
# Os comparadores em iaddr: primário >=, secundário <, os dois juntos.
RANGE = (5 << 4) | (2 << 8) | (1 << 12)


def _code(records: list[Record]) -> bytes:
    """Monta o ELF das instruções que o RVFI registrou."""
    code = {
        r["pc_rdata"]: (r["insn"], 4 if r["insn"] & WIDE == WIDE else 2)
        for r in records
    }
    return elf_image(code)


def _segments(events: list[dict[str, Any]]) -> list[list[int]]:
    """Separa os endereços decodificados nos pontos de perda."""
    found: list[list[int]] = [[]]
    for event in events:
        if event.get("event") == "lost":
            found.append([])
        elif "insn" in event:
            found[-1].append(event["pc"])
    return [segment for segment in found if segment]


def _find(executed: list[int], segment: list[int], start: int) -> int:
    """Acha o trecho no caminho executado, a partir de ``start``."""
    size = len(segment)
    for index in range(start, len(executed) - size + 1):
        end = index + size
        if executed[index:end] == segment:
            return index
    check_true(False, f"trecho que o hart não executou: {segment[:8]}")
    return start


def _tcodes(stream: bytes) -> set[int]:
    """Lê os TCODEs sem o decodificador sob teste.

    Cada byte leva o MSEO nos dois bits baixos, 3 no fim da
    mensagem, e o TCODE são os 6 bits altos do primeiro byte.
    ``0xFF`` entre mensagens é ociosidade.
    """
    found: set[int] = set()
    first = True
    for byte in stream:
        if first and byte == IDLE_BYTE:
            continue
        if first:
            found.add(byte >> 2)
        first = byte & MESSAGE_END == MESSAGE_END
    return found


async def _run(dut: Dut, prog: Program, trace: TraceSession) -> list[Record]:
    """Roda o programa até o fim do trace."""
    await run_program(
        dut, prog.words, max_cycles=40000, boot_fetch=True, drain=DRAIN
    )
    return trace.finish()


@cocotb.test()
async def test_lost_trace_resynchronizes(dut: Dut) -> None:
    """Sem parar o hart, a fila transborda e o trace recomeça certo."""

    def slow(cycle: int) -> bool:
        return cycle > SLOW_CYCLES or cycle % SLOW == 0

    prog = build_calls()
    trace = TraceSession(dut, 0, ready=slow, control=SYNC_16)
    records = await _run(dut, prog, trace)
    events = decode(_code(records), bytes(trace.stream), OPTIONS, PROTOCOL)
    lost = [event for event in events if event.get("event") == "lost"]
    check_true(bool(lost), "nenhuma perda sinalizada")
    check_equal(trace.stalls, 0, "o hart não pode parar")
    executed = [r["pc_rdata"] for r in records if r["valid"]]
    segments = _segments(events)
    start = 0
    for segment in segments:
        start = _find(executed, segment, start) + len(segment)
    check_true(
        prog.at["done"] in segments[-1], "o fim não voltou depois da perda"
    )
    cocotb.log.info(
        "%d perdas, %d trechos, %d de %d instruções",
        len(lost),
        len(segments),
        sum(map(len, segments)),
        len(executed),
    )


@cocotb.test()
async def test_address_filter(dut: Dut) -> None:
    """Um filtro por faixa de endereços deixa só a função no trace."""
    prog = build_calls()
    low, high = 0x200, 0x208
    writes = (
        (COMPARATOR_CONTROL, RANGE),
        (COMPARATOR_PRIMARY, low),
        (COMPARATOR_SECONDARY, high),
        (FILTER_CONTROL, MATCH_FIRST),
        (TE_INST_FILTERS, 1),
    )
    trace = TraceSession(dut, 0, writes=writes)
    records = await _run(dut, prog, trace)
    events = decode(_code(records), bytes(trace.stream), OPTIONS, PROTOCOL)
    decoded = [event["pc"] for event in events if "insn" in event]
    executed = [
        r["pc_rdata"]
        for r in records
        if r["valid"] and low <= r["pc_rdata"] < high
    ]
    check_true(len(executed) > 1, "o programa não passa pela faixa")
    check_equal(decoded, executed, "caminho filtrado")


@cocotb.test(skip=NTRACE)
async def test_time_and_context(dut: Dut) -> None:
    """Os pacotes de sincronização levam o tempo e o contexto."""
    prog = build_calls()
    trace = TraceSession(dut, 0, writes=((TS_CONTROL, TIMESTAMP),))
    records = await _run(dut, prog, trace)
    events = trace.check_path(records, OPTIONS)
    contexts = [e for e in events if e.get("event") == "context"]
    check_true(bool(contexts), "nenhum pacote com contexto")
    times = [e["time"] for e in contexts]
    check_true(None not in times, f"pacote sem tempo: {times}")
    check_equal(times, sorted(times), "o tempo não pode voltar")
    check_true(times[-1] > times[0], f"o tempo não anda: {times}")
    # O núcleo não informa contexto, e o campo sai em zero.
    check_equal({e["context"] for e in contexts}, {0}, "contexto")


@cocotb.test(skip=not NTRACE)
async def test_every_message(dut: Dut) -> None:
    """Todo TCODE sai do codificador e é decodificado.

    O mesmo programa roda em BTM e em HTM com o Ownership ligado, e em
    HTM com um destino lento, que faz a fila transbordar.
    """

    def slow(cycle: int) -> bool:
        return cycle > SLOW_CYCLES or cycle % SLOW == 0

    prog = build_calls()
    seen: set[int] = set()
    for mode in (BRANCH_MODE, HISTORY_MODE):
        trace = TraceSession(dut, 0, mode=mode, control=SYNC_16 | OWNERSHIP)
        records = await _run(dut, prog, trace)
        events = trace.check_path(records, OPTIONS, PROTOCOL)
        names = {event.get("event") for event in events}
        check_true("context" in names, f"Ownership não decodificado: {names}")
        found = _tcodes(bytes(trace.stream))
        cocotb.log.info("modo %#x: TCODEs %s", mode >> 4, sorted(found))
        seen |= found
    trace = TraceSession(dut, 0, ready=slow, control=SYNC_16)
    records = await _run(dut, prog, trace)
    events = decode(_code(records), bytes(trace.stream), OPTIONS, PROTOCOL)
    check_true(
        any(event.get("event") == "lost" for event in events),
        "Error não decodificado",
    )
    executed = [r["pc_rdata"] for r in records if r["valid"]]
    start = 0
    for segment in _segments(events):
        start = _find(executed, segment, start) + len(segment)
    found = _tcodes(bytes(trace.stream))
    cocotb.log.info("com perda: TCODEs %s", sorted(found))
    seen |= found
    check_equal(sorted(seen), sorted(TCODES), "TCODEs emitidos")
