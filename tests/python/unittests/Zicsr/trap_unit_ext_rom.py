"""Testes do módulo trap_unit com memória de instruções externa.

O trap_unit com uma memória de instruções no barramento que começa logo
após a BOOT_MEMORY (256 KiB) e uma memória de dados em 0x40000000: a
memória de instruções é memória principal, pois a cache de instruções e
a de dados a servem como a memória de dados.
"""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zicsr.trap_unit import (
    CAUSE_LOAD_MISALIGNED,
    CROSSING,
    IN_WORD,
    OP_LOAD,
    probe,
)

MAIN_MEMORY = [0x1000, 0x3FF00, 0x40000000, 0x43FFFFF0, 0x60000000]
OUTSIDE_MAIN_MEMORY = [0x0, 0xFFC]


@cocotb.test()
async def test_halfword_inside_a_word_is_executed_in_the_rom(
    dut: Dut,
"""Verifica halfword dentro de uma palavra de instruções e de dados.
    """Verifica halfword dentro de uma palavra na memória de instruções e na memória de dados.

    O acesso é executado na memória de instruções e na memória de dados,
    sem exceção.
    """
    for opcode, funct3, _ in IN_WORD:
        for base in MAIN_MEMORY:
            check_equal(
                (await probe(dut, opcode, funct3, ea=base + 1))[0],
                0,
                (opcode, funct3, hex(base)),
            )


@cocotb.test()
async def test_access_crossing_a_word_is_executed_in_the_rom(
    """Verifica acesso que cruza uma palavra em instruções e em dados.
) -> None:
    """Verifica acesso que cruza uma palavra na memória de instruções e na memória de dados.

    O acesso é executado na memória de instruções e na memória de dados,
    sem exceção.
    """
    for opcode, funct3, offset, _ in CROSSING:
        for base in MAIN_MEMORY:
            check_equal(
                (await probe(dut, opcode, funct3, ea=base + offset))[0],
                0,
                (opcode, funct3, offset, hex(base)),
            )


@cocotb.test()
async def test_boot_memory_traps(dut: Dut) -> None:
    """Verifica que a memória de boot não executa o desalinhado.

    A BOOT_MEMORY gera a exceção.
    """
    for opcode, funct3, cause in IN_WORD:
        for base in OUTSIDE_MAIN_MEMORY:
            check_equal(
                await probe(dut, opcode, funct3, ea=base + 1),
                (1, 0, cause, base + 1),
                (opcode, funct3, hex(base)),
            )


@cocotb.test()
"""Verifica que o acesso na ultima palavra de instruções nao cruza.
    dut: Dut,
) -> None:
    """Verifica que o acesso na ultima palavra da memória de instruções nao cruza.

    A última palavra da memória de instruções é seguida pelo buraco
    acima dela, então um load que cruza o seu fim gera exceção.
    """
    check_equal(
        await probe(dut, OP_LOAD, 0b010, ea=0x3FFFF),
        (1, 0, CAUSE_LOAD_MISALIGNED, 0x3FFFF),
    )
