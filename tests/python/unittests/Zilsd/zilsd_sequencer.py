"""Testes do zilsd_sequencer.

Cada ``ld`` e ``sd`` com registrador par (os 16 pares, com todas as
bases) vira os dois acessos de palavra que o manual permite, na ordem
que preserva o registrador base até a última micro-operação.
Registradores ímpares, outros opcodes e uma instrução inválida não
ativam o sequenciador, e um flush recomeça a sequência.
"""

import cocotb
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal
from tests.python.unittests.Zca.zc_reference import LOAD, enc_i, enc_s
from tests.python.unittests.Zcmp.zcmp_sequencer import start

DOUBLE = 3
WORD = 2
IMMEDIATE = -20


def _expected_load(rd: int, rs1: int) -> list[tuple[int, int]]:
    """Devolva as micro-operações de um ``ld``.

    Parameters
    ----------
    rd : int
        Registrador par de destino.
    rs1 : int
        Registrador base.

    Returns
    -------
    list[tuple[int, int]]
        Pares (instrução, palavra alta).
    """
    ops = [
        (enc_i(IMMEDIATE, rs1, WORD, rd + hi if rd else 0, LOAD), hi)
        for hi in (0, 1)
    ]
    # o registrador base só pode ser escrito pela última
    return ops[::-1] if rd == rs1 else ops


def _expected_store(rs2: int, rs1: int) -> list[tuple[int, int]]:
    """Devolva as micro-operações de um ``sd``.

    Parameters
    ----------
    rs2 : int
        Registrador par de origem.
    rs1 : int
        Registrador base.

    Returns
    -------
    list[tuple[int, int]]
        Pares (instrução, palavra alta).
    """
    return [
        (enc_s(IMMEDIATE, rs2 + hi if rs2 else 0, rs1, WORD), hi)
        for hi in (0, 1)
    ]


async def _run(dut: Dut, word: int, expected: list[tuple[int, int]]) -> None:
    """Aceite as micro-operações de uma instrução e confira cada uma.

    Antes de cada aceitação o sequenciador fica um ciclo parado, como
    numa bolha da detecção de hazards, e não pode avançar.

    Parameters
    ----------
    dut : Dut
        Topo ``zilsd_sequencer``.
    word : int
        Instrução de 32 bits em IF/ID.
    expected : list[tuple[int, int]]
        Pares (instrução, palavra alta).
    """
    signal(dut, "i_instr").value = word
    signal(dut, "i_valid").value = 1
    for step, (want, hi) in enumerate(expected):
        for accept in (0, 1):
            signal(dut, "i_accept").value = accept
            await Timer(1, unit="ns")
            tag = f"{word:08x} micro {step}"
            check_equal(int(signal(dut, "o_active").value), 1, tag)
            check_equal(int(signal(dut, "o_instr").value), want, tag)
            check_equal(int(signal(dut, "o_hi").value), hi, tag)
            more = int(step < len(expected) - 1)
            check_equal(int(signal(dut, "o_more").value), more, tag)
            await RisingEdge(dut.i_clk)


@cocotb.test()
async def every_register_pair(dut: Dut) -> None:
    """Compare ``ld`` e ``sd`` com todo par e toda base.

    Parameters
    ----------
    dut : Dut
        Topo ``zilsd_sequencer``.
    """
    await start(dut)
    for pair in range(0, 32, 2):
        for rs1 in range(32):
            load = enc_i(IMMEDIATE, rs1, DOUBLE, pair, LOAD)
            await _run(dut, load, _expected_load(pair, rs1))
            store = enc_s(IMMEDIATE, pair, rs1, DOUBLE)
            await _run(dut, store, _expected_store(pair, rs1))


@cocotb.test()
async def flush_restarts_the_sequence(dut: Dut) -> None:
    """Um flush depois da primeira micro-operação recomeça o par.

    Parameters
    ----------
    dut : Dut
        Topo ``zilsd_sequencer``.
    """
    await start(dut)
    word = enc_i(IMMEDIATE, 3, DOUBLE, 4, LOAD)
    signal(dut, "i_instr").value = word
    signal(dut, "i_valid").value = 1
    signal(dut, "i_accept").value = 1
    await RisingEdge(dut.i_clk)
    signal(dut, "i_flush").value = 1
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    signal(dut, "i_flush").value = 0
    await _run(dut, word, _expected_load(4, 3))


@cocotb.test()
async def other_words_are_left_alone(dut: Dut) -> None:
    """Outra instrução, registrador ímpar ou i_valid baixo não ativam.

    Parameters
    ----------
    dut : Dut
        Topo ``zilsd_sequencer``.
    """
    await start(dut)
    signal(dut, "i_valid").value = 1
    ignored = (
        enc_i(0, 1, DOUBLE, 5, LOAD),
        enc_s(0, 5, 1, DOUBLE),
        enc_i(0, 1, WORD, 4, LOAD),
        enc_s(0, 4, 1, WORD),
        enc_i(0, 1, DOUBLE, 4),
    )
    for word in ignored:
        signal(dut, "i_instr").value = word
        await Timer(1, unit="ns")
        check_equal(int(signal(dut, "o_active").value), 0, f"{word:x}")
        check_equal(int(signal(dut, "o_more").value), 0, f"{word:x}")
    signal(dut, "i_instr").value = enc_i(0, 1, DOUBLE, 4, LOAD)
    signal(dut, "i_valid").value = 0
    await Timer(1, unit="ns")
    check_equal(int(signal(dut, "o_active").value), 0, "invalid")
