"""Testes da legalidade do FENCE.I.

Com a extensão Zifencei, FENCE.I é uma instrução legal: não gera trap e
o programa segue.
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
from tests.python.unittests.cores.sdram_stall import addi, jal_self, lui, sw
from tests.python.unittests.dut import Dut

FENCE_I = 0x0000100F


def build() -> list[int]:
    """Monte o programa de teste.

    Returns
    -------
    list[int]
        Palavras do programa, com o tratador em HANDLER_WORD.
    """
    program = [
        NOP,
        addi(5, 0, HANDLER_WORD * 4),
        csrrw(0, MTVEC, 5),
        lui(7, DATA_BASE >> 12),
        lui(11, LOG_BASE >> 12),
        addi(11, 11, LOG_BASE & 0xFFF),
        addi(10, 0, 0),
        FENCE_I,
        addi(10, 10, 1),
        FENCE_I,
        addi(10, 10, 1),
        sw(10, 7, 4),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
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
async def test_fence_i_is_legal_with_zifencei(dut: Dut) -> None:
    """Verifica que FENCE.I é legal com Zifencei.

    Dois FENCE.I rodam sem trap e a instrução depois de cada um executa.
    """
    dmem = await run_program(dut, build(), max_cycles=2000)
    check_true(
        LOG_BASE not in dmem,
        f"FENCE.I trapped with mcause {dmem.get(LOG_BASE)}",
    )
    check_equal(dmem[DATA_BASE + 4], 2)
