"""Testes do trace de dados nas instruções do Zcmp.

Cada ``cm.push`` e ``cm.pop`` faz vários acessos com um só registro
RVFI, então os executados saem das portas de dados: os stores têm de
ser os da porta de escrita, e cada load tem de ler o que o último store
gravou.
"""

from typing import Any

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.etrace_data import (
    DATA_TRACING,
    DIFFERENTIAL,
)
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.cores.zcmp import PROGRAM
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import read, watch
from tests.python.utils.trace_session import DRAIN, TraceSession

WORD_BYTES = 4
# trTeDataStallEna.
DATA_STALL = 1 << 4


def _in_order(found: list[Any], executed: list[Any]) -> bool:
    """Diz se os itens aparecem nessa ordem, com faltas."""
    left = iter(executed)
    return all(item in left for item in found)


async def _run(dut: Dut, data: int) -> tuple[list[Any], list[Any], Any]:
    """Roda o programa e dá os eventos e os stores da porta."""
    words = [int(word, 16) for word in PROGRAM.split()]
    written: list[tuple[int, ...]] = []

    def sample() -> None:
        port: Any = dut
        if str(port.o_dmem_wren.value) == "1":
            written.append(read(port, "o_dmem_addr", "o_dmem_wdata"))

    task = watch(dut, sample)
    trace = TraceSession(dut, data=data)
    await run_program(
        dut, words, max_cycles=20000, boot_fetch=True, drain=DRAIN
    )
    records = trace.finish()
    task.cancel()
    events = trace.check_path(records, {"type-bits": "1"})
    words_written = [
        (address, value)
        for address, value in written
        if address % WORD_BYTES == 0
    ]
    return events, words_written, trace


def _accesses(events: list[Any]) -> list[Any]:
    """Os loads e stores de uma palavra decodificados."""
    return [
        e
        for e in events
        if e.get("operation") in ("load", "store") and e["size"] == WORD_BYTES
    ]


def _stores(accesses: list[Any]) -> list[tuple[int, int]]:
    """Endereço e valor de cada store."""
    return [
        (e["address"], e["value"])
        for e in accesses
        if e["operation"] == "store"
    ]


def _check_loads(accesses: list[Any]) -> int:
    """Cada load lê o que o último store decodificado gravou."""
    memory: dict[int, int] = {}
    loads = 0
    for access in accesses:
        address, value = access["address"], access["value"]
        if access["operation"] == "store":
            memory[address] = value
        elif address in memory:
            check_equal(value, memory[address], f"load de {address:#x}")
            loads += 1
    return loads


@cocotb.test()
async def test_zcmp_accesses(dut: Dut) -> None:
    """Com o hart parado na fila cheia, saem todos os acessos."""
    events, written, _ = await _run(dut, DATA_TRACING | DATA_STALL)
    accesses = _accesses(events)
    stores = _stores(accesses)
    check_equal(
        [e for e in events if e.get("event") == "lost"], [], "houve perda"
    )
    check_true(bool(stores), "nenhum store decodificado")
    check_equal(stores, written[: len(stores)], "stores")
    check_true(_check_loads(accesses) > 0, "nenhum load conferido")


@cocotb.test()
async def test_data_loss_is_reported(dut: Dut) -> None:
    """Sem parar o hart, a perda é informada e o resto confere."""
    events, written, _ = await _run(dut, DATA_TRACING | DIFFERENTIAL)
    lost = [e for e in events if e.get("event") == "lost"]
    stores = _stores(_accesses(events))
    check_true(bool(lost), "a perda de dados não foi informada")
    check_true(len(stores) < len(written), "nada se perdeu")
    check_true(_in_order(stores, written), f"stores errados: {stores}")
