"""Testes do zihintntl_decode.

A extensão Zihintntl reivindica as quatro dicas ntl.p1, ntl.pall,
ntl.s1 e ntl.all (ADD com rd = rs1 = x0 e rs2 de x2 a x5) e nenhuma
outra palavra.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal

OP = 0b0110011
FIRST_RS2 = 2
LAST_RS2 = 5
NTL_WORDS = {
    "ntl.p1": 0x00200033,
    "ntl.pall": 0x00300033,
    "ntl.s1": 0x00400033,
    "ntl.all": 0x00500033,
}


def add_word(rd: int, rs1: int, rs2: int) -> int:
    """Codifica uma palavra ADD.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Primeiro registrador fonte.
    rs2 : int
        Segundo registrador fonte.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (rs2 << 20) | (rs1 << 15) | (rd << 7) | OP


async def _is_hint(dut: Dut, instr: int):
    dut.i_instr.value = instr
    await Timer(1, unit="ns")
    check_equal(
        int(signal(dut, "o_dec.claim").value), 0, "dica nao reivindica"
    )
    return int(signal(dut, "o_dec.hint").value)


@cocotb.test()
async def test_manual_reference_encodings(dut: Dut) -> None:
    """Verifica as codificações de referência do manual.

    As quatro dicas têm as palavras que o manual dá.
    """
    for name, word in NTL_WORDS.items():
        check_equal(add_word(0, 0, (word >> 20) & 31), word, name)
        check_equal(await _is_hint(dut, word), 1, name)


@cocotb.test()
async def test_claims_only_rs2_two_to_five(dut: Dut) -> None:
    """Verifica que só rs2 de dois a cinco é reivindicado.

    Todo outro rs2 deixa o ADD em paz.
    """
    for rs2 in range(32):
        want = 1 if FIRST_RS2 <= rs2 <= LAST_RS2 else 0
        got = await _is_hint(dut, add_word(0, 0, rs2))
        check_equal(got, want, f"rs2 x{rs2}")


@cocotb.test()
async def test_leaves_everything_else_alone(dut: Dut) -> None:
    """Verifica que todo o resto é deixado em paz.

    Um rd ou rs1 não nulo, outro funct3 ou funct7, ou outro opcode
    desfaz a reivindicação.
    """
    base = NTL_WORDS["ntl.p1"]
    for bit in (*range(7, 20), *range(25, 32), *range(0, 7)):
        got = await _is_hint(dut, base ^ (1 << bit))
        check_equal(got, 0, f"bit {bit}")
    for instr in (0x00000013, 0x0000100F, 0x0100000F, 0x40200033):
        check_equal(await _is_hint(dut, instr), 0, f"{instr:#x}")
