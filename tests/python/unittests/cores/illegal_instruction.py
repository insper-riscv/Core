"""Testa a instrução ilegal no núcleo.

Uma instrução que o RV32IM não define causa trap com mcause 2 e não
tem efeito.

O tratador registra o mcause de cada trap e retoma depois da
instrução. As codificações legais vizinhas das ilegais (SUB, SRA,
SRAI, FENCE, MUL) não podem causar trap.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    b_type,
    i_type,
    jal_self,
    lui,
    r_type,
    s_type,
    sw,
)
from tests.python.unittests.dut import Dut

LOG_BASE = DATA_BASE + 0x100
HANDLER_WORD = 64
MTVEC, MEPC, MCAUSE = 0x305, 0x341, 0x342
SYSTEM = 0x73


def csrrw(rd: int, csr: int, rs1: int) -> int:
    """Codifica a instrução csrrw.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    csr : int
        Endereço do CSR.
    rs1 : int
        Registrador fonte.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (csr << 20) | (rs1 << 15) | (1 << 12) | (rd << 7) | SYSTEM


def csrrs(rd: int, csr: int, rs1: int) -> int:
    """Codifica a instrução csrrs.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    csr : int
        Endereço do CSR.
    rs1 : int
        Registrador fonte.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (csr << 20) | (rs1 << 15) | (2 << 12) | (rd << 7) | SYSTEM


MRET = 0x30200073
NOP = addi(0, 0, 0)

ILLEGAL = [
    0x00000000,  # tudo zero
    0xFFFFFFFF,  # tudo um
    0x00000001,  # uma codificação comprimida
    i_type(0x03, 1, 0b011, 7, 0),  # load com funct3 = 011
    s_type(0b100, 7, 2, 0),  # store com funct3 = 100
    b_type(0b010, 1, 2, 8),  # branch com funct3 = 010
    i_type(0x67, 1, 0b001, 0, 0),  # jalr com funct3 = 001
    i_type(0x13, 1, 0b001, 2, 0x400),  # slli com funct7 = 0100000
    i_type(0x13, 1, 0b101, 2, 0x200),  # srli/srai com funct7 = 0010000
    r_type(1, 0b001, 2, 3, 0x20),  # sll com funct7 = 0100000
    r_type(1, 0b000, 2, 3, 0x02),  # add com funct7 = 0000010
    0x0000200F,  # misc-mem com funct3 = 010
    0x0000100F,  # fence.i, que exige a extensão Zifencei
    0x0000007F,  # um opcode que nenhuma extensão usa
]
LEGAL = [
    r_type(4, 0b000, 2, 3, 0x20),  # sub
    r_type(4, 0b101, 2, 3, 0x20),  # sra
    i_type(0x13, 4, 0b101, 2, 0x401),  # srai
    0x0FF0000F,  # fence
    r_type(4, 0b000, 2, 3, 0x01),  # mul
]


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
        addi(1, 0, 0x55),  # x1 sobrevive a toda instrução ilegal que o escreve
        addi(2, 0, 6),
        addi(3, 0, 7),
        addi(10, 0, 0),
    ]
    for word in ILLEGAL + LEGAL:
        program += [word, addi(10, 10, 1)]
    program += [
        sw(1, 7, 0),
        sw(10, 7, 4),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    check_true(len(program) < HANDLER_WORD)
    program += [NOP] * (HANDLER_WORD - len(program))
    program += [
        csrrs(6, MCAUSE, 0),
        sw(6, 11, 0),
        addi(11, 11, 4),
        csrrs(8, MEPC, 0),
        addi(8, 8, 4),
        csrrw(0, MEPC, 8),
        MRET,
    ]
    return program


@cocotb.test()
async def test_illegal_instructions_trap(dut: Dut) -> None:
    """Verifica que instruções ilegais causam trap.

    Toda palavra ilegal causa um trap com causa 2, retoma depois dela e
    não muda nada.
    """
    dmem = await run_program(dut, build(), max_cycles=4000)
    for i in range(len(ILLEGAL)):
        check_equal(
            dmem.get(LOG_BASE + 4 * i),
            2,
            f"trap {i}: mcause {dmem.get(LOG_BASE + 4 * i)}",
        )
    check_true(
        LOG_BASE + 4 * len(ILLEGAL) not in dmem, "a legal instruction trapped"
    )
    check_equal(
        dmem[DATA_BASE], 0x55, "an illegal instruction wrote its destination"
    )
    check_equal(
        dmem[DATA_BASE + 4],
        len(ILLEGAL) + len(LEGAL),
        "the program did not resume after each trap",
    )
