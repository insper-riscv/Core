"""Testes dos blocos do codificador de trace, um por entidade.

O ``TOPLEVEL`` do cocotb escolhe o teste: pilha de retorno, preditor,
cache de destinos, envelope, fila, filtro e registradores.
"""

from typing import Any

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import read

SETTLE_NS = 1


async def _clock(dut: Any, **zeros: int) -> None:
    """Liga o clock, zera as entradas e passa um ciclo."""
    for name, value in zeros.items():
        getattr(dut, name).value = value
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    await FallingEdge(dut.i_clk)


async def _pulse(dut: Any, **inputs: int) -> None:
    """Aplica as entradas num ciclo e volta os pulsos a zero."""
    for name, value in inputs.items():
        getattr(dut, name).value = value
    await RisingEdge(dut.i_clk)
    await FallingEdge(dut.i_clk)
    for name in inputs:
        if name not in ("i_address", "i_data_in", "i_index", "i_taken"):
            getattr(dut, name).value = 0


@cocotb.test()
async def test_return_stack(dut: Dut) -> None:
    """Verifica a ordem, o descarte do mais antigo e o esvaziamento."""
    stack: Any = dut
    await _clock(stack, i_clear=0, i_push=0, i_pop=0, i_address=0)
    check_equal(read(stack, "o_valid"), (0,), "vazia")
    for value in range(1, 6):
        await _pulse(stack, i_push=1, i_address=value)
    found: list[int] = []
    for _ in range(4):
        found += read(stack, "o_top")
        await _pulse(stack, i_pop=1)
    check_equal(found, [5, 4, 3, 2], "o mais antigo saiu")
    check_equal(read(stack, "o_valid"), (0,), "vazia depois dos pops")
    await _pulse(stack, i_push=1, i_address=9)
    await _pulse(stack, i_clear=1, i_push=1, i_address=7)
    await _pulse(stack, i_pop=1)
    check_equal(read(stack, "o_valid"), (0,), "só o empilhado no clear")
    await _pulse(stack, i_push=1, i_address=3)
    await _pulse(stack, i_push=1, i_pop=1, i_address=4)
    check_equal(read(stack, "o_top"), (4,), "a troca põe o novo no topo")
    await _pulse(stack, i_pop=1)
    check_equal(read(stack, "o_valid"), (0,), "a troca não cresce a pilha")


@cocotb.test()
async def test_branch_predictor(dut: Dut) -> None:
    """Verifica que a previsão só muda depois de dois erros."""
    table: Any = dut
    await _clock(table, i_clear=0, i_update=0, i_index=1, i_taken=0)
    seen: list[int] = []
    for taken in (1, 1, 1, 0, 0, 0):
        seen += read(table, "o_predict")
        await _pulse(table, i_update=1, i_index=1, i_taken=taken)
    check_equal(seen, [0, 1, 1, 1, 1, 0], "previsões")
    await _pulse(table, i_clear=1)
    check_equal(read(table, "o_predict"), (0,), "estado inicial")


@cocotb.test()
async def test_jump_cache(dut: Dut) -> None:
    """Verifica acerto, conflito de índice e invalidação."""
    cache: Any = dut
    await _clock(cache, i_clear=0, i_store=0, i_invalidate=0, i_address=0)
    await _pulse(cache, i_store=1, i_address=0x21)
    check_equal(read(cache, "o_hit"), (1,), "guardado")
    cache.i_address.value = 0x31
    await Timer(SETTLE_NS, unit="ns")
    check_equal(read(cache, "o_hit"), (0,), "mesmo índice, outro destino")
    await _pulse(cache, i_invalidate=1, i_address=0x31)
    cache.i_address.value = 0x21
    await Timer(SETTLE_NS, unit="ns")
    check_equal(read(cache, "o_hit"), (0,), "invalidado")


@cocotb.test()
async def test_packer(dut: Dut) -> None:
    """Verifica a compressão por sinal, o cabeçalho e o srcID."""
    packer: Any = dut
    cases = (
        (0x7F, 0, 1),
        (0x80, 0, 2),
        (-1, 0, 1),
        (-129, 0, 2),
        (0x123456, 1, 3),
    )
    for value, source_on, size in cases:
        payload = value % (1 << 128)
        packer.i_payload.value = payload
        packer.i_source_on.value = source_on
        packer.i_source.value = 0x5A
        await Timer(SETTLE_NS, unit="ns")
        length, packet = read(packer, "o_length", "o_bytes")
        check_equal(length, size + 1 + source_on, f"comprimento de {value}")
        check_equal(packet & 0xFF, size, "campo length")
        body = packet >> (8 * (1 + source_on))
        mask = (1 << (8 * size)) - 1
        check_equal(body & mask, payload & mask, "carga")


@cocotb.test()
async def test_queue(dut: Dut) -> None:
    """Verifica as transferências e a recusa com a fila cheia."""
    queue: Any = dut
    await _clock(queue, i_rst=1, i_push=0, i_bytes=0, i_length=1, i_ready=0)
    queue.i_rst.value = 0
    packet = int.from_bytes(bytes(range(1, 7)), "little")
    for _ in range(9):
        await _pulse(queue, i_push=1, i_bytes=packet, i_length=6)
    check_equal(read(queue, "o_free"), (0,), "cheia")
    queue.i_ready.value = 1
    beats: list[tuple[int, ...]] = []
    for _ in range(40):
        stream = queue.o_stream
        if int(stream.valid.value):
            beats.append(read(stream, "last", "bytes", "data"))
        await RisingEdge(queue.i_clk)
        await FallingEdge(queue.i_clk)
    check_equal(len(beats), 16, "duas transferências por pacote aceito")
    check_equal(beats[0], (0, 3, 0x04030201), "primeira")
    check_equal(beats[1][:2], (1, 1), "última, com dois bytes")
    check_equal(beats[1][2] & 0xFFFF, 0x0605, "bytes finais")


@cocotb.test()
async def test_filter(dut: Dut) -> None:
    """Verifica o filtro por faixa de endereço e o pedido dele."""
    block: Any = dut
    block.i_filter_instr.value = 1
    block.i_filter_data.value = 0
    filtering = block.i_filter
    for name in ("match_privilege", "match_cause", "match_interrupt",
                 "first_select", "match_second", "second_select",
                 "privileges", "interrupt", "causes"):  # fmt: skip
        getattr(filtering, name).value = 0
    filtering.enable.value = 1
    filtering.match_first.value = 1
    # iaddr >= 0x100 e iaddr < 0x200, com pedido de endereço.
    values = {
        "primary_input": 0,
        "secondary_input": 0,
        "primary_function": 5,
        "secondary_function": 2,
        "match_mode": 1,
        "primary_notify": 1,
        "primary_match": 0x100,
        "secondary_match": 0x200,
    }
    for name, value in values.items():
        getattr(block.i_first, name).value = value
        getattr(block.i_second, name).value = 0
    block.i_daddr.value = 0
    found: list[tuple[int, ...]] = []
    for address in (0xFC, 0x100, 0x1FC, 0x200):
        block.i_rhti.iaddr.value = address
        await Timer(SETTLE_NS, unit="ns")
        found.append(read(block, "o_instr", "o_data", "o_notify"))
    check_equal(found, [(0, 1, 0), (1, 1, 1), (1, 1, 1), (0, 1, 1)])


@cocotb.test()
async def test_registers(dut: Dut) -> None:
    """Verifica a ativação, a identificação e os campos sem hardware."""
    regs: Any = dut
    await _clock(
        regs, i_rst=1, i_write=0, i_address=0, i_data_in=0, i_empty=1,
        i_overflow=0, i_trace_on=0, i_trace_off=0, i_time=0,
    )  # fmt: skip
    regs.i_rst.value = 0

    async def write(word: int, value: int) -> None:
        await _pulse(regs, i_write=1, i_address=word, i_data_in=value)

    async def value_of(word: int) -> int:
        regs.i_address.value = word
        await Timer(SETTLE_NS, unit="ns")
        return read(regs, "o_data_out")[0]

    await write(2, 0xFF)
    # Os bits 7 e 6 informam a forma do retorno implícito do hardware.
    check_equal(await value_of(2), 0xC0, "inativo não guarda")
    await write(0, 1)
    await write(0, 1 | 6 << 4 | 1 << 16)
    check_equal(await value_of(0), 1 | 1 << 3 | 6 << 4 | 1 << 16, "controle")
    check_equal(await value_of(1), 0x00120101, "trTeImpl: E-Trace 2.1")
    await write(2, 0x300)
    check_equal(await value_of(2) & 0x700, 0, "sem modos da N-Trace")
    await write(0, 0)
    check_equal(await value_of(0), 1 << 3, "desativado, só vazio")
