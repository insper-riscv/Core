"""Testes de Zihintntl e Zihintpause no núcleo.

As cinco dicas executam como nop.

Cada dica roda com valores não nulos nos registradores x2 a x5 e em x0,
e nenhum registrador muda nem há exceção. O resultado é guardado logo
depois, e um tratador conta qualquer exceção.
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
    addi,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.dut import Dut

HANDLER_WORD = 128
RESULT_BASE = 0x200
COUNT_OFFSET = 0x100
PAUSE = 0x0100000F
NTL_HINTS = (0x00200033, 0x00300033, 0x00400033, 0x00500033)
HINTS = (*NTL_HINTS, PAUSE)
VALUES = {2: 0x22, 3: 0x33, 4: 0x44, 5: 0x55}
CANARY = 0x7B


def build() -> list[int]:
    """Monta o programa: cada dica e depois cada registrador guardado.

    Returns
    -------
    list[int]
        Palavras do programa, com o tratador de exceção.
    """
    program = [
        NOP,
        lui(7, DATA_BASE >> 12),
        addi(13, 0, HANDLER_WORD * 4),
        csrrw(0, MTVEC, 13),
        addi(6, 0, CANARY),
    ]
    program += [addi(reg, 0, val) for reg, val in VALUES.items()]
    for word in HINTS:
        program.append(word)
        # Uso em sequência dos registradores que a dica lê.
        program.append(sw(2, 7, RESULT_BASE))
    for reg in (2, 3, 4, 5, 6, 0):
        program.append(sw(reg, 7, RESULT_BASE + 4 * (reg + 1)))
    program += [
        sw(12, 7, COUNT_OFFSET),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    check_true(len(program) < HANDLER_WORD, len(program))
    program += [NOP] * (HANDLER_WORD - len(program))
    handler = [
        addi(12, 12, 1),
        csrrs(10, MEPC, 0),
        addi(10, 10, 4),
        csrrw(0, MEPC, 10),
        MRET,
    ]
    return [*program, *handler]


@cocotb.test()
async def test_hints_execute_as_nop(dut: Dut) -> None:
    """Verifica que as dicas executam como nop.

    Nenhum registrador muda, x0 continua zero e nenhuma exceção é
    contada.
    """
    dmem = await run_program(dut, build(), max_cycles=3000)
    check_equal(dmem.get(DATA_BASE + COUNT_OFFSET), 0, "an exception")
    check_equal(dmem.get(DATA_BASE + RESULT_BASE), VALUES[2], "x2 after hint")
    want = {**VALUES, 6: CANARY, 0: 0}
    for reg, value in want.items():
        got = dmem.get(DATA_BASE + RESULT_BASE + 4 * (reg + 1))
        check_equal(got, value, f"x{reg}: {got}")
