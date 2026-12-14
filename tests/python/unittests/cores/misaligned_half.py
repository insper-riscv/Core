"""Testa o acesso de meia palavra desalinhado no núcleo.

Um acesso de meia palavra no deslocamento 1 roda na memória de dados; um
acesso desalinhado fora da memória principal causa trap.

LH, LHU e SH no deslocamento 1 ficam dentro de uma palavra, então o
núcleo os executa. Qualquer acesso desalinhado fora da memória
principal (a memória de boot e a memória de instruções direta), mesmo
dentro de uma palavra, causa trap com mcause 4 ou 6 e não tem efeito. Os
acessos que cruzam uma palavra rodam na unidade de dois passos, que o
teste CoreMisaligned cobre.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import (
    HANDLER_WORD,
    LOG_BASE,
    MCAUSE,
    MEPC,
    MRET,
    MTVEC,
    NOP,
    csrrs,
    csrrw,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    i_type,
    jal_self,
    lui,
    s_type,
    sw,
)
from tests.python.unittests.dut import Dut

BUFFER = DATA_BASE + 0x200
WORD0, WORD1, HALFWORD = 0x44F6A577, 0x00112233, 0xBEEF
UNTOUCHED = 0x55


def lw(rd: int, rs1: int, imm: int) -> int:
    """Codifica a instrução lw.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador base.
    imm : int
        Deslocamento imediato.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return i_type(0x03, rd, 0b010, rs1, imm)


def lh(rd: int, rs1: int, imm: int) -> int:
    """Codifica a instrução lh.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador base.
    imm : int
        Deslocamento imediato.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return i_type(0x03, rd, 0b001, rs1, imm)


def lhu(rd: int, rs1: int, imm: int) -> int:
    """Codifica a instrução lhu.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador base.
    imm : int
        Deslocamento imediato.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return i_type(0x03, rd, 0b101, rs1, imm)


def sh(rs2: int, rs1: int, imm: int) -> int:
    """Codifica a instrução sh.

    Parameters
    ----------
    rs2 : int
        Registrador com o dado a gravar.
    rs1 : int
        Registrador base.
    imm : int
        Deslocamento imediato.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return s_type(0b001, rs1, rs2, imm)


def load_constant(rd: int, value: int) -> list[int]:
    """Gera as instruções que carregam uma constante num registrador.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    value : int
        Constante de 32 bits.

    Returns
    -------
    list[int]
        Palavras lui e addi que formam a constante.
    """
    upper = (value + 0x800) >> 12
    return [lui(rd, upper & 0xFFFFF), addi(rd, rd, value - (upper << 12))]


TRAPPING = [  # (instrução, mcause esperado)
    (lh(24, 15, 1), 4),
    (lh(24, 16, 1), 4),
    (sh(24, 16, 1), 6),
]
RESULT = {
    "lh": 2,
    "lhu": 3,
    "lw_word1": 4,
    "lw_word0": 5,
    "untouched": 6,
    "resumed": 7,
    "word0_after": 8,
    "word1_after": 9,
}


def slot(name: str) -> int:
    """Calcula o deslocamento em bytes de um resultado nos dados.

    Parameters
    ----------
    name : str
        Nome do resultado em RESULT.

    Returns
    -------
    int
        Deslocamento em bytes a partir de DATA_BASE.
    """
    return 4 * RESULT[name]


def build() -> list[int]:
    """Monta o programa de teste, com o tratador de trap no fim.

    Returns
    -------
    list[int]
        Palavras do programa.
    """
    program = [
        NOP,
        addi(5, 0, HANDLER_WORD * 4),
        csrrw(0, MTVEC, 5),
        lui(7, DATA_BASE >> 12),
        lui(11, LOG_BASE >> 12),
        addi(11, 11, LOG_BASE & 0xFFF),
        addi(8, 7, BUFFER - DATA_BASE),
        addi(24, 0, UNTOUCHED),
        addi(10, 0, 0),
        lui(15, 1),
        lui(16, 2),
        *load_constant(12, WORD0),
        sw(12, 8, 0),
        *load_constant(12, WORD1),
        sw(12, 8, 4),
        *load_constant(13, HALFWORD),
        lh(20, 8, 1),
        sw(20, 7, slot("lh")),
        lhu(21, 8, 1),
        sw(21, 7, slot("lhu")),
        sh(13, 8, 5),
        lw(22, 8, 4),
        sw(22, 7, slot("lw_word1")),
        lw(23, 8, 0),
        sw(23, 7, slot("lw_word0")),
    ]
    for word, _ in TRAPPING:
        program += [word, addi(10, 10, 1)]
    program += [
        sw(24, 7, slot("untouched")),
        sw(10, 7, slot("resumed")),
        lw(25, 8, 0),
        sw(25, 7, slot("word0_after")),
        lw(26, 8, 4),
        sw(26, 7, slot("word1_after")),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    check_true(len(program) < HANDLER_WORD, len(program))
    program += [NOP] * (HANDLER_WORD - len(program))
    program += [
        csrrs(6, MCAUSE, 0),
        sw(6, 11, 0),
        addi(11, 11, 4),
        csrrs(28, MEPC, 0),
        addi(28, 28, 4),
        csrrw(0, MEPC, 28),
        MRET,
    ]
    return program


@cocotb.test()
async def test_halfword_at_offset_one_runs_and_the_rest_traps(
    dut: Dut,
) -> None:
    """Verifica que meia palavra no offset 1 roda e o resto dá trap.

    Os três acessos rodam com os bytes certos; cada um dos três fora
    da memória principal causa um trap e não muda nada.
    """
    dmem = await run_program(dut, build(), max_cycles=6000)
    check_equal(
        dmem[DATA_BASE + slot("lh")],
        0xFFFFF6A5,
        hex(dmem[DATA_BASE + slot("lh")]),
    )
    check_equal(
        dmem[DATA_BASE + slot("lhu")],
        0x0000F6A5,
        hex(dmem[DATA_BASE + slot("lhu")]),
    )
    check_equal(
        dmem[DATA_BASE + slot("lw_word1")],
        0x00BEEF33,
        hex(dmem[DATA_BASE + slot("lw_word1")]),
    )
    check_equal(
        dmem[DATA_BASE + slot("lw_word0")],
        WORD0,
        "the store at offset 1 touched the neighbour word",
    )
    for i, (_, cause) in enumerate(TRAPPING):
        check_equal(
            dmem.get(LOG_BASE + 4 * i),
            cause,
            f"trap {i}: mcause {dmem.get(LOG_BASE + 4 * i)}",
        )
    check_true(
        LOG_BASE + 4 * len(TRAPPING) not in dmem,
        "an access that should run trapped",
    )
    check_equal(
        dmem[DATA_BASE + slot("untouched")],
        UNTOUCHED,
        "a trapped load wrote its destination",
    )
    check_equal(
        dmem[DATA_BASE + slot("resumed")],
        len(TRAPPING),
        "the program did not resume after each trap",
    )
    check_equal(
        dmem[DATA_BASE + slot("word0_after")],
        WORD0,
        "a trapped store changed the buffer",
    )
    check_equal(
        dmem[DATA_BASE + slot("word1_after")],
        0x00BEEF33,
        "a trapped store changed the buffer",
    )
