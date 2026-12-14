"""Testes do núcleo RV32E (IS_BASE_E = true).

Com IS_BASE_E = true o núcleo é um RV32E: x0 a x15 funcionam, e uma
instrução que usa x16 a x31 como rd, rs1 ou rs2 gera trap com mcause 2
e não tem efeito. O registrador misa anuncia a base E (bit 4) no lugar
da base I (bit 8).

O tratador registra o mcause de cada trap e retoma depois da instrução.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.sdram_stall import (
    add,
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
MISA = 0x301
SYSTEM = 0x73
MRET = 0x30200073
NOP = addi(0, 0, 0)


def csrrw(rd: int, csr: int, rs1: int) -> int:
    """Monta csrrw.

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
    """Monta csrrs.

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


ILLEGAL = [
    addi(16, 0, 1),  # rd = x16
    addi(1, 16, 1),  # rs1 = x16
    add(1, 2, 31),  # rs2 = x31
    add(20, 2, 3),  # rd = x20
    s_type(0b010, 2, 17, 0),  # sw com rs2 = x17
    s_type(0b010, 18, 2, 0),  # sw com rs1 = x18
    i_type(0x03, 1, 0b010, 19, 0),  # lw com rs1 = x19
    b_type(0b000, 16, 2, 8),  # beq com rs1 = x16
    lui(31, 1),  # rd = x31
]
LEGAL = [
    addi(15, 0, 3),  # o último registrador do RV32E
    add(14, 15, 15),
    r_type(13, 0b000, 15, 14, 0x00),
    csrrs(12, MCAUSE, 0),
]


def build() -> list[int]:
    """Monta o programa de teste, com o tratador de trap.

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
        addi(1, 0, 0x55),  # x1 deve sobreviver a toda ilegal
        addi(2, 0, 6),
        addi(3, 0, 7),
        addi(10, 0, 0),
    ]
    for word in ILLEGAL + LEGAL:
        program += [word, addi(10, 10, 1)]
    program += [
        sw(1, 7, 0),
        sw(10, 7, 4),
        sw(13, 7, 8),
        addi(9, 0, 1),
        sw(9, 7, DONE_ADDR - DATA_BASE),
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
async def test_registers_above_x15_trap(dut: Dut) -> None:
    """Verifica que registradores acima de x15 geram trap.

    Todo uso de x16 a x31 gera trap uma vez com causa 2 e retoma depois
    dele, e x0 a x15 continuam funcionando.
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
    check_equal(dmem[DATA_BASE], 0x55, "an illegal instruction wrote x1")
    check_equal(
        dmem[DATA_BASE + 4],
        len(ILLEGAL) + len(LEGAL),
        "the program did not resume after each trap",
    )
    check_equal(dmem[DATA_BASE + 8], 9, "x13 = x15 + x14 = 3 + 6 is wrong")


@cocotb.test()
async def test_misa_announces_the_e_base(dut: Dut) -> None:
    """Verifica que misa anuncia a base E.

    O bit E está ligado, o bit I desligado (o bit E é o complemento do
    bit I) e o bit M ligado, porque o núcleo tem M.
    """
    program = [
        NOP,
        lui(7, DATA_BASE >> 12),
        csrrs(6, MISA, 0),
        sw(6, 7, 0),
        addi(9, 0, 1),
        sw(9, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    dmem = await run_program(dut, program, max_cycles=400)
    misa = dmem[DATA_BASE]
    check_equal(misa, 0x40001010, f"misa {misa:#010x}")
    check_true(misa & (1 << 4), "the E bit is clear")
    check_true(not misa & (1 << 8), "the I bit is set")
