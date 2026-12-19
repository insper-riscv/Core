"""Testes do zcmp_sequencer.

Cada instrução do Zcmp (todos os valores de rlist e spimm) gera a
sequência de micro-operações do manual, uma por ciclo de aceitação, e a
sequência recomeça depois de um flush. A referência escreve as
micro-operações a partir da disposição da pilha que o Spike usa: ra no
menor endereço e o registrador s de maior número no topo.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal
from tests.python.unittests.Zca.zc_reference import (
    ILLEGAL,
    LOAD,
    SP,
    enc_i,
    enc_s,
)

RA = 1
A0 = 10
A1 = 11
MAX_RLIST = 15
FIRST_RLIST = 4
LAST_UNSTACKED_RLIST = 14
LIST_LIMITS = (8, 12, 15)
SPIMM_STEP = 16
JALR = 0b1100111
KINDS = {"push": 0, "pop": 1, "popretz": 2, "popret": 3}


def _reg(k: int) -> int:
    """Devolva o registrador do k-ésimo lugar da lista.

    Parameters
    ----------
    k : int
        Posição na lista: 0 é ra, 1 e 2 são s0 e s1, depois s2 e mais.

    Returns
    -------
    int
        Número do registrador.
    """
    return RA if k == 0 else (7 + k if k < 3 else 15 + k)


def _sreg(field: int) -> int:
    """Devolva o registrador s de um campo de 3 bits dos movimentos.

    Parameters
    ----------
    field : int
        Campo de 3 bits.

    Returns
    -------
    int
        Número do registrador.
    """
    return 8 + field if field < 2 else 16 + field


def _stack_encoding(kind: str, rlist: int, spimm: int) -> int:
    """Monte a instrução de 16 bits de push, pop, popret ou popretz.

    Parameters
    ----------
    kind : str
        Uma chave de ``KINDS``.
    rlist : int
        Campo rlist.
    spimm : int
        Campo spimm.

    Returns
    -------
    int
        Instrução de 16 bits.
    """
    sel = 0b11000 | (KINDS[kind] << 1)
    return (0b101 << 13) | (sel << 8) | (rlist << 4) | (spimm << 2) | 0b10


def _move_encoding(low: int, first: int, second: int) -> int:
    """Monte cm.mva01s (``low`` = 3) ou cm.mvsa01 (``low`` = 1).

    Parameters
    ----------
    low : int
        Bits [6:5].
    first : int
        Campo r1s.
    second : int
        Campo r2s.

    Returns
    -------
    int
        Instrução de 16 bits.
    """
    code = (0b101 << 13) | (0b011 << 10) | (first << 7) | (low << 5)
    return code | (second << 2) | 0b10


def _stack_sequence(kind: str, rlist: int, spimm: int) -> list[int]:
    """Devolva as micro-operações esperadas de uma instrução de pilha.

    Parameters
    ----------
    kind : str
        Uma chave de ``KINDS``.
    rlist : int
        Campo rlist.
    spimm : int
        Campo spimm.

    Returns
    -------
    list[int]
        Instruções de 32 bits.
    """
    count = rlist - 3 if rlist < MAX_RLIST else 13
    base = 16 * (1 + sum(rlist >= limit for limit in LIST_LIMITS))
    adj = base + SPIMM_STEP * spimm
    if kind == "push":
        stores = [
            enc_s(-4 * (count - k), _reg(k), SP, 2) for k in range(count)
        ]
        return [*stores, enc_i(-adj, SP, 0, SP)]
    loads = [
        enc_i(adj - 4 * (count - k), SP, 2, _reg(k), LOAD)
        for k in range(count)
    ]
    done = [*loads, enc_i(adj, SP, 0, SP)]
    if kind == "popretz":
        done.append(enc_i(0, 0, 0, A0))
    if kind in ("popret", "popretz"):
        done.append(enc_i(0, RA, 0, 0, JALR))
    return done


async def _run(
    dut: Dut, encoding: int, expected: list[int], *, partial: bool = False
) -> None:
    """Aceite as micro-operações de uma instrução e confira cada uma.

    Parameters
    ----------
    dut : Dut
        Topo ``zcmp_sequencer``.
    encoding : int
        Instrução de 16 bits em IF/ID.
    expected : list[int]
        Micro-operações esperadas.
    partial : bool
        Só o começo da sequência é aceito, então nenhuma é a última.
    """
    signal(dut, "i_instr").value = 0xFFFF0000 | encoding
    signal(dut, "i_valid").value = 1
    signal(dut, "i_accept").value = 1
    for step, want in enumerate(expected):
        await Timer(1, unit="ns")
        check_equal(int(signal(dut, "o_active").value), 1, "active")
        got = int(signal(dut, "o_instr").value)
        check_equal(got, want, f"{encoding:04x} micro {step}")
        last = step == len(expected) - 1 and not partial
        check_equal(int(signal(dut, "o_more").value), int(not last), "more")
        await RisingEdge(dut.i_clk)


async def start(dut: Dut) -> None:
    """Rode o clock e aplique o reset.

    Parameters
    ----------
    dut : Dut
        ``zcmp_sequencer`` ou o sequenciador do Zilsd, que tem as
        mesmas entradas.
    """
    signal(dut, "i_instr").value = 0
    signal(dut, "i_valid").value = 0
    signal(dut, "i_accept").value = 0
    signal(dut, "i_flush").value = 0
    signal(dut, "i_rst").value = 1
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    signal(dut, "i_rst").value = 0


@cocotb.test()
async def stack_instructions(dut: Dut) -> None:
    """Compare as micro-operações de push, pop, popret e popretz.

    Parameters
    ----------
    dut : Dut
        Topo ``zcmp_sequencer``.
    """
    await start(dut)
    for kind in KINDS:
        for rlist in range(FIRST_RLIST, MAX_RLIST + 1):
            for spimm in range(4):
                encoding = _stack_encoding(kind, rlist, spimm)
                await _run(dut, encoding, _stack_sequence(kind, rlist, spimm))


@cocotb.test()
async def register_moves(dut: Dut) -> None:
    """Compare as micro-operações de cm.mva01s e cm.mvsa01.

    Parameters
    ----------
    dut : Dut
        Topo ``zcmp_sequencer``.
    """
    await start(dut)
    for first in range(8):
        for second in range(8):
            to_a = [
                enc_i(0, _sreg(first), 0, A0),
                enc_i(0, _sreg(second), 0, A1),
            ]
            await _run(dut, _move_encoding(3, first, second), to_a)
            if first != second:
                to_s = [
                    enc_i(0, A0, 0, _sreg(first)),
                    enc_i(0, A1, 0, _sreg(second)),
                ]
                await _run(dut, _move_encoding(1, first, second), to_s)


@cocotb.test()
async def flush_restarts_the_sequence(dut: Dut) -> None:
    """Um flush no meio da sequência a recomeça do início.

    Parameters
    ----------
    dut : Dut
        Topo ``zcmp_sequencer``.
    """
    await start(dut)
    sequence = _stack_sequence("popret", 6, 1)
    encoding = _stack_encoding("popret", 6, 1)
    await _run(dut, encoding, sequence[:3], partial=True)
    signal(dut, "i_flush").value = 1
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    signal(dut, "i_flush").value = 0
    await _run(dut, encoding, sequence)


@cocotb.test()
async def other_words_are_left_alone(dut: Dut) -> None:
    """Uma palavra que não é do Zcmp não ativa o sequenciador.

    Parameters
    ----------
    dut : Dut
        Topo ``zcmp_sequencer``.
    """
    await start(dut)
    signal(dut, "i_valid").value = 1
    for word in (0x4501, 0x9002, 0x00000013, ILLEGAL & 0xFFFF, 0xA002):
        signal(dut, "i_instr").value = word
        await Timer(1, unit="ns")
        check_equal(int(signal(dut, "o_active").value), 0, f"{word:x}")
        check_equal(int(signal(dut, "o_more").value), 0, f"{word:x}")
    signal(dut, "i_instr").value = _stack_encoding("push", 5, 0)
    signal(dut, "i_valid").value = 0
    await Timer(1, unit="ns")
    check_equal(int(signal(dut, "o_active").value), 0, "invalid")
