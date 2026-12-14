"""Testes da extensão Zimop no núcleo.

Os 32 mop.r.n e os 8 mop.rr.n escrevem zero em rd e nunca geram trap.

Cada codificação roda com um destino que guarda um valor não nulo, uma
fonte não nula, rd = rs1 em algumas e rd = x0 em outras. O resultado é
gravado logo após a instrução (encaminhamento da própria instrução), e
um tratador conta qualquer exceção.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import (
    MEPC,
    MRET,
    MTVEC,
    NOP,
    csrrs,
    csrrw,
)
from tests.python.unittests.cores.sdram_stall import (
    add,
    addi,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zimop.zimop_decode import mop_r, mop_rr

HANDLER_WORD = 256
RESULT_BASE = 0x200
COUNT_OFFSET = 0x100
SOURCE_VALUE = 0x12345678
DIRTY = 0x55
X0_PROBE = 21
FIRST_DEST = 15
X0_CASE = 3
ENCODINGS = 40
MOP_R_COUNT = 32


def _case(i: int) -> tuple[int, int]:
    """Devolva rd e rs1 da i-ésima codificação.

    Parameters
    ----------
    i : int
        Índice da codificação.

    Returns
    -------
    tuple[int, int]
        Registrador de destino e de origem.
    """
    rd = FIRST_DEST + (i % 6)
    rs1 = 5
    if i % 4 == 1:
        rs1 = rd
    if i % 7 == X0_CASE:
        rd = 0
    return rd, rs1


def _prologue() -> list[int]:
    """Devolva a preparação: vetor de trap, fonte e ponteiro de dados.

    Returns
    -------
    list[int]
        Palavras do prólogo.
    """
    return [
        NOP,
        lui(7, DATA_BASE >> 12),
        lui(5, SOURCE_VALUE >> 12),
        addi(5, 5, SOURCE_VALUE & 0xFFF),
        addi(13, 0, HANDLER_WORD * 4),
        csrrw(0, MTVEC, 13),
    ]


def _encoding(i: int) -> list[int]:
    """Devolva as instruções que executam a i-ésima codificação.

    Parameters
    ----------
    i : int
        Índice da codificação.

    Returns
    -------
    list[int]
        Palavras das instruções.
    """
    rd, rs1 = _case(i)
    code: list[int] = []
    if rd:
        code.append(addi(rd, 0, DIRTY))
        if rs1 == rd:
            code.append(addi(rd, 0, 7))
    if i < MOP_R_COUNT:
        code.append(mop_r(i, rd, rs1))
    else:
        code.append(mop_rr(i - MOP_R_COUNT, rd, rs1, 5 + (i % 3)))
    probe = rd
    if rd == 0:
        probe = X0_PROBE
        code.append(add(probe, 0, 5))
    return [*code, sw(probe, 7, RESULT_BASE + 4 * i)]


def _handler() -> list[int]:
    """Devolva o handler: conta a exceção e pula a palavra.

    Returns
    -------
    list[int]
        Palavras do handler.
    """
    return [
        addi(12, 12, 1),
        csrrs(10, MEPC, 0),
        addi(10, 10, 4),
        csrrw(0, MEPC, 10),
        MRET,
    ]


def build() -> list[int]:
    """Monte o programa que executa as 40 codificações.

    Returns
    -------
    list[int]
        Palavras do programa.
    """
    program = _prologue()
    for i in range(ENCODINGS):
        program += _encoding(i)
    program += [
        sw(12, 7, COUNT_OFFSET),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    check_true(len(program) < HANDLER_WORD, len(program))
    program += [NOP] * (HANDLER_WORD - len(program))
    return program + _handler()


@cocotb.test()
async def test_zimop_writes_zero_without_trapping(
    dut: Dut,
) -> None:
    """Verifica que o Zimop escreve zero sem gerar trap.

    Todo destino lê zero, x0 continua zero e encaminha zero, e a
    contagem de exceções continua zero.
    """
    dmem = await run_program(dut, build(), max_cycles=6000)
    check_equal(dmem.get(DATA_BASE + COUNT_OFFSET), 0, "an exception")
    for i in range(ENCODINGS):
        rd, _ = _case(i)
        got = dmem.get(DATA_BASE + RESULT_BASE + 4 * i)
        want = SOURCE_VALUE if rd == 0 else 0
        check_equal(got, want, f"encoding {i}, rd x{rd}: {got}")
