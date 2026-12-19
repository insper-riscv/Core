"""Testes do trace de dados da E-Trace com o núcleo.

Os acessos que o ``riscv-tools trace decode`` reconstrói dos pacotes de
dados têm de ser os loads, stores e acessos a CSR que o RVFI registrou,
na ordem.
"""

import cocotb

from tests.python.unittests.checks import check_true
from tests.python.unittests.cores.etrace import build_calls
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.cores.trace_retire import Program, build
from tests.python.unittests.dut import Dut
from tests.python.utils.trace_session import (
    DRAIN,
    NO_ZCA,
    TraceSession,
)

# trTeDataTracing e a compressão do endereço por diferença.
DATA_TRACING = 2
DIFFERENTIAL = 2 << 18
LOAD, STORE, SYSTEM = 0x03, 0x23, 0x73
WIDE = 3


def _expected(records: list[dict[str, int]]) -> list[tuple[str, int]]:
    """Tira do RVFI os acessos a dados, na ordem."""
    found: list[tuple[str, int]] = []
    for record in records:
        insn = record["insn"]
        opcode = insn & 0x7F
        if not record["valid"]:
            continue
        if opcode in (LOAD, STORE):
            operation = "load" if opcode == LOAD else "store"
            found.append((operation, record["mem_addr"]))
        elif opcode == SYSTEM and (insn >> 12) & WIDE:
            found.append(("csr", insn >> 20))
    return found


async def _trace(dut: Dut, prog: Program, data: int) -> None:
    """Roda um programa e compara os acessos decodificados."""
    trace = TraceSession(dut, data=data)
    await run_program(
        dut, prog.words, max_cycles=20000, boot_fetch=True, drain=DRAIN
    )
    records = trace.finish()
    events = trace.check_path(records, {**NO_ZCA, "type-bits": "1"})
    decoded: list[tuple[str, int]] = [
        (e["operation"], e["address"]) for e in events if "operation" in e
    ]
    executed = _expected(records)
    check_true(bool(decoded), "nenhum acesso decodificado")
    matches: list[int] = [
        start
        for start in range(len(executed) - len(decoded) + 1)
        if executed[start:][: len(decoded)] == decoded
    ]
    check_true(
        bool(matches),
        f"acessos diferentes: {decoded[:6]} e {executed[:6]}",
    )
    cocotb.log.info("%d acessos, %d bytes", len(decoded), len(trace.stream))


@cocotb.test()
async def test_loads_stores_and_csrs(dut: Dut) -> None:
    """Verifica os acessos com o endereço inteiro e em diferença."""
    for data in (DATA_TRACING, DATA_TRACING | DIFFERENTIAL):
        for prog in (build(), build_calls()):
            await _trace(dut, prog, data)
