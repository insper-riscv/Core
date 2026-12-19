"""Teste do filtro das instruções do Debug Module."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

EBREAK = 0x00100073
DRET = 0x7B200073
# Passam como chegaram: addi, lw, sw, csrrw, fence.i e ecall.
PASSED = (
    0x00100093,
    0x00002503,
    0x00A52023,
    0x7B441073,
    0x0000100F,
    0x00000073,
)
# Viram zero: beq, jal, jalr, auipc, mret, mnret, c.nop, c.ebreak.
REJECTED = (
    0x00000463,
    0x0000006F,
    0x00000067,
    0x00000017,
    0x30200073,
    0x70200073,
    0x00000001,
    0x00009002,
)


async def _apply(dut: Dut, word: int) -> tuple[int, int, int]:
    """Aplica uma palavra e lê as três saídas.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    word : int
        Instrução.

    Returns
    -------
    tuple of int
        o_instr, o_dret e o_ebreak.
    """
    dut.i_instr.value = word
    await Timer(1, unit="ns")
    return (
        int(dut.o_instr.value),
        int(dut.o_dret.value),
        int(dut.o_ebreak.value),
    )


@cocotb.test()
async def test_the_filter_classifies_each_instruction(dut: Dut) -> None:
    """Passa, rejeita ou marca EBREAK e DRET."""
    for word in PASSED:
        check_equal(await _apply(dut, word), (word, 0, 0), hex(word))
    for word in REJECTED:
        check_equal(await _apply(dut, word), (0, 0, 0), hex(word))
    check_equal(await _apply(dut, EBREAK), (EBREAK, 0, 1))
    check_equal(await _apply(dut, DRET), (DRET, 1, 0))
