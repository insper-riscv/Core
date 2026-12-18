"""Testes do fetch_access, a permissão de busca em EX.

Com a Zca e as falhas de acesso, confere que uma instrução de 32 bits em
endereço 2 mod 4 falha quando a PMP nega qualquer das duas palavras, que
mtval aponta a primeira que falhou e que as outras instruções só olham a
palavra do PC.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

PC = 0x102
NEXT_WORD = 0x104


async def _fetch(dut: Dut, pc: int, size: int, denied: int) -> tuple[int, int]:
    """Aplica uma busca e devolve a permissão e o endereço da falha."""
    dut.i_pc.value = pc
    dut.i_pc4.value = pc + size
    dut.i_denied.value = denied
    await Timer(1, unit="ns")
    return int(dut.o_ok.value), int(dut.o_fault_addr.value)


@cocotb.test()
async def test_split_instruction_checks_both_words(dut: Dut) -> None:
    """Nega cada palavra de uma instrução que ocupa duas."""
    check_equal((await _fetch(dut, PC, 4, 0))[0], 1, "allowed")
    check_equal(await _fetch(dut, PC, 4, 1), (0, PC), "low word")
    check_equal(await _fetch(dut, PC, 4, 2), (0, NEXT_WORD), "high word")
    check_equal(await _fetch(dut, PC, 4, 3), (0, PC), "both words")


@cocotb.test()
async def test_one_word_instruction(dut: Dut) -> None:
    """A segunda negação não vale para uma instrução de uma palavra."""
    for pc, size in ((0x100, 2), (PC, 2), (0x100, 4)):
        check_equal((await _fetch(dut, pc, size, 2))[0], 1, f"{pc:#x} {size}")
        check_equal(await _fetch(dut, pc, size, 1), (0, pc), f"{pc:#x}")
