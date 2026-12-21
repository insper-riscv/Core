"""Testes da sinalização de exceção sem Zicsr.

Sem Zicsr o núcleo não tem CSRs: a exceção é sinalizada em o_trap e a
instrução não tem efeito.

ECALL, EBREAK, uma codificação indefinida, um JALR com funct3 diferente
de 0 e um load e um store desalinhados na memória de instruções direta
levantam o_trap por um ciclo cada, com o código de mcause em
o_trap_cause e o PC da instrução em o_trap_pc. O núcleo não redireciona
o PC (o JALR ilegal aponta para o início do programa), não escreve
registrador e não inicia acesso à memória.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.fetch_stall import jalr
from tests.python.unittests.cores.illegal_instruction import NOP
from tests.python.unittests.cores.misaligned_half import lw
from tests.python.unittests.cores.sdram_stall import addi, jal_self, lui, sw
from tests.python.unittests.dut import Dut

MIN_TRAP_CYCLE = 4

ECALL = 0x00000073
EBREAK = 0x00100073
UNDEFINED = 0xFFFFFFFF
# JALR com funct3 = 1, ilegal: se redirecionasse, o programa recomeçaria.
ILLEGAL_JALR = jalr(24, 0, 0) | (1 << 12)
SENTINEL = 0x55
IMEM_PAGE = 0x2


def build() -> list[int]:
    """Monta o programa com as seis instruções que geram exceção.

    Returns
    -------
    list[int]
        O programa codificado.
    """
    return [
        NOP,
        addi(24, 0, SENTINEL),
        lui(16, IMEM_PAGE),
        lui(7, DATA_BASE >> 12),
        ECALL,
        EBREAK,
        UNDEFINED,
        ILLEGAL_JALR,
        lw(24, 16, 2),
        sw(24, 16, 2),
        sw(24, 7, 8),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]


EXPECTED = [
    (4 * 4, 11),
    (5 * 4, 3),
    (6 * 4, 2),
    (7 * 4, 2),
    (8 * 4, 4),
    (9 * 4, 6),
]


@cocotb.test()
async def test_trap_is_signalled_without_effect(dut: Dut) -> None:
    """Verifica que a exceção é sinalizada sem efeito.

    Cada uma das seis instruções levanta o_trap uma vez, com a sua
    causa e o seu PC, e não altera nada.
    """
    seen: list[tuple[int, int]] = []

    cycles = [0]

    def watch(dut: Dut) -> None:
        """Confere o ciclo atual e registra as exceções sinalizadas.

        Parameters
        ----------
        dut
            Entidade sob teste.
        """
        trap = int(dut.o_trap.value)
        cycles[0] += 1
        check_equal(
            int(dut.o_trap_take.value),
            trap,
            "o_trap_take differs from o_trap without Zicsr",
        )
        # A primeira busca responde com uma palavra vazia antes de a
        # memória de programa ser lida.
        if trap and cycles[0] > MIN_TRAP_CYCLE:
            seen.append(
                (int(dut.o_trap_pc.value), int(dut.o_trap_cause.value))
            )
        check_true(
            not int(dut.o_ext_rden.value) and not int(dut.o_ext_wren.value),
            "a trapped access reached the bus",
        )

    dmem = await run_program(dut, build(), monitor=watch, max_cycles=2000)
    check_equal(seen, EXPECTED, f"signalled {seen}, expected {EXPECTED}")
    check_equal(
        dmem[DATA_BASE + 8],
        SENTINEL,
        "a trapped instruction wrote its destination register",
    )
