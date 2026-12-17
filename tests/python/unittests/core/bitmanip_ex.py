"""Testes do bitmanip_ex.

Com todas as extensões de manipulação de bits, confere que o resultado é
o da unidade cujo bit está ligado, que o imediato substitui rs2 nas
formas com OP-IMM e que sem unidade de bits o resultado é zero.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal, pseudo_random
from tests.python.unittests.dut import Dut
from tests.python.utils.bitmanip import INSTRUCTIONS, Instruction

# Posição, no vetor de unidades, da unidade de cada extensão
UNIT_BITS = {"Zba": 5, "Zbb": 6, "Zbs": 7, "Zbkb": 8, "Zbc": 9, "Zbkx": 10}
UNIT_COUNT = 11
PAIRS = 40


def _unit(instr: Instruction) -> int:
    """Devolve o vetor de unidades da instrução.

    Parameters
    ----------
    instr : Instruction
        Instrução.

    Returns
    -------
    int
        Um bit ligado; o que a Zbb divide com a Zbkb é da unidade Zbkb.
    """
    for name in ("Zbkb", "Zbc", "Zba", "Zbb", "Zbs", "Zbkx"):
        if name in instr.extensions:
            return 1 << UNIT_BITS[name]
    return 0


def _drive(
    dut: Dut, instr: Instruction, operands: tuple[int, int, int]
) -> int:
    """Aplica a instrução e os operandos nas portas.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    instr : Instruction
        Instrução.
    operands : tuple[int, int, int]
        rs1, rs2 e um valor de enchimento para o campo que a instrução
        não usa.

    Returns
    -------
    int
        O segundo operando que a instrução vê.
    """
    rs1, rs2, noise = operands
    immediate = instr.immediate
    dut.i_unit.value = _unit(instr)
    dut.i_op.value = instr.op
    dut.i_opcode.value = instr.opcode
    dut.i_rs1.value = rs1
    dut.i_rs2.value = noise if immediate else rs2
    dut.i_imm.value = (rs2 & 31 if immediate else noise & 31) << 20
    return rs2 & 31 if immediate else rs2


@cocotb.test()
async def test_selects_the_unit(dut: Dut) -> None:
    """Compara o resultado de cada instrução com o modelo."""
    values = pseudo_random(23, 3 * PAIRS, 32)
    for instr in INSTRUCTIONS:
        for i in range(PAIRS):
            operands = (values[3 * i], values[3 * i + 1], values[3 * i + 2])
            second = _drive(dut, instr, operands)
            await Timer(1, unit="ns")
            got = int(dut.o_result.value)
            want = instr.spec(operands[0], second)
            check_equal(
                got, want, f"{instr.name} {operands[0]:#x} {second:#x}"
            )


@cocotb.test()
async def test_zero_without_a_bit_unit(dut: Dut) -> None:
    """Confere que as outras unidades não recebem resultado."""
    dut.i_rs1.value = 0xFFFFFFFF
    dut.i_rs2.value = 0xFFFFFFFF
    dut.i_imm.value = 0
    dut.i_opcode.value = 0b0110011
    for op in range(32):
        dut.i_op.value = op
        for unit in (0, 1, 2, 4, 8, 16):
            dut.i_unit.value = unit
            await Timer(1, unit="ns")
            check_equal(int(dut.o_result.value), 0, f"unit {unit} op {op}")
