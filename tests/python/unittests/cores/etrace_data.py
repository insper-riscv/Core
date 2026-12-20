"""Testes do trace de dados da E-Trace com o núcleo.

Os acessos que o ``riscv-tools trace decode`` reconstrói dos pacotes de
dados têm de ser os loads, stores e acessos a CSR do programa, na ordem,
com o endereço, o tamanho e o valor. Os loads e stores saem do RVFI, e
os das instruções do Zcmp, que fazem vários acessos, das portas de
dados.
"""

from typing import Any, NamedTuple

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.etrace import build_calls
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.cores.trace_retire import Program, build
from tests.python.unittests.dut import Dut
from tests.python.utils.rvfi import Record
from tests.python.utils.trace_session import (
    DRAIN,
    NO_ZCA,
    TraceSession,
    decode,
    elf_image,
)

# trTeDataTracing, só endereços, só valores e endereço por diferença.
DATA_TRACING = 2
NO_VALUE = 1 << 16
NO_ADDRESS = 1 << 17
DIFFERENTIAL = 2 << 18
LOAD, STORE, SYSTEM = 0x03, 0x23, 0x73
WIDE = 3
# funct3 dos CSR com imediato no lugar de rs1.
IMMEDIATE = 4


class Access(NamedTuple):
    """Um acesso, com ``None`` no que não se conhece ou não sai."""

    operation: str
    address: int | None
    value: int | None
    size: int


def _memory(record: Record) -> Access:
    """Lê o load ou store de um registro RVFI."""
    operation = "load" if record["mem_rmask"] else "store"
    mask = record["mem_rmask"] or record["mem_wmask"]
    low = (mask & -mask).bit_length() - 1
    size = mask.bit_count()
    word = record[f"mem_{'r' if operation == 'load' else 'w'}data"]
    value = (word >> (8 * low)) & ((1 << (8 * size)) - 1)
    return Access(operation, record["mem_addr"], value, size)


def _expected(records: list[Record]) -> list[Access]:
    """Tira do RVFI os acessos a dados, na ordem."""
    found: list[Access] = []
    for record in records:
        insn = record["insn"]
        opcode = insn & 0x7F
        if not record["valid"]:
            continue
        if opcode in (LOAD, STORE):
            found.append(_memory(record))
        elif opcode == SYSTEM and (insn >> 12) & WIDE:
            old = record["rd_wdata"] if record["rd_addr"] else None
            found.append(Access("csr", insn >> 20, old, 0))
    return found


def _decoded(events: list[dict[str, Any]]) -> list[Access]:
    """Tira dos eventos decodificados os acessos."""
    return [
        Access(e["operation"], e["address"], e["value"], e["size"])
        for e in events
        if "operation" in e
    ]


def _same(found: Access, wanted: Access, shown: int) -> bool:
    """Compara um acesso com o executado, no que a opção deixa sair."""
    hidden = found.operation != "csr"
    address = None if shown & NO_ADDRESS and hidden else wanted.address
    if (found.operation, found.size, found.address) != (
        wanted.operation,
        wanted.size,
        address,
    ):
        return False
    if shown & NO_VALUE:
        return found.value is None
    return wanted.value is None or found.value == wanted.value


def _check(decoded: list[Access], executed: list[Access], data: int) -> None:
    """Os decodificados são um trecho contínuo dos executados."""
    check_true(bool(decoded), "nenhum acesso decodificado")
    check_true(
        any(
            all(
                _same(found, wanted, data)
                for found, wanted in zip(
                    decoded, executed[start:], strict=False
                )
            )
            for start in range(len(executed) - len(decoded) + 1)
        ),
        f"acessos diferentes: {decoded[:6]} e {executed[:6]}",
    )


async def _trace(dut: Dut, prog: Program, data: int) -> None:
    """Roda um programa e compara os acessos decodificados."""
    trace = TraceSession(dut, data=data)
    await run_program(
        dut, prog.words, max_cycles=20000, boot_fetch=True, drain=DRAIN
    )
    records = trace.finish()
    events = trace.check_path(records, {**NO_ZCA, "type-bits": "1"})
    decoded = _decoded(events)
    _check(decoded, _expected(records), data)
    cocotb.log.info("%d acessos, %d bytes", len(decoded), len(trace.stream))


@cocotb.test()
async def test_loads_stores_and_csrs(dut: Dut) -> None:
    """Verifica os acessos com o endereço inteiro e em diferença."""
    for data in (DATA_TRACING, DATA_TRACING | DIFFERENTIAL):
        for prog in (build(), build_calls()):
            await _trace(dut, prog, data)


@cocotb.test()
async def test_address_only_and_data_only(dut: Dut) -> None:
    """Verifica as opções de só endereços e de só valores."""
    for data in (DATA_TRACING | NO_VALUE, DATA_TRACING | NO_ADDRESS):
        for prog in (build(), build_calls()):
            await _trace(dut, prog, data)


@cocotb.test()
async def test_data_without_instructions(dut: Dut) -> None:
    """O fluxo de dados sai sozinho, sem o de instruções."""
    trace = TraceSession(dut, data=DATA_TRACING, instructions=False)
    await run_program(
        dut, build().words, max_cycles=20000, boot_fetch=True, drain=DRAIN
    )
    records = trace.finish()
    events = decode(
        elf_image({0: (0x13, 4)}), bytes(trace.stream), {"type-bits": "1"}
    )
    check_equal([e for e in events if "insn" in e], [], "instruções no fluxo")
    _check(_decoded(events), _expected(records), DATA_TRACING)
