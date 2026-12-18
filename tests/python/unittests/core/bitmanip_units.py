"""Testes do bitmanip_units.

Com todas as extensões de manipulação de bits, confere que o resultado é
o da unidade cujo bit está ligado, na saída das operações rápidas ou na
das lentas, que o imediato substitui rs2 nas formas com OP-IMM e que sem
unidade de bits as saídas valem zero.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal, pseudo_random
from tests.python.unittests.dut import Dut
from tests.python.utils.bitmanip import INSTRUCTIONS
from tests.python.utils.bitmanip_checks import SLOW, drive

PAIRS = 40


@cocotb.test()
async def test_selects_the_unit(dut: Dut) -> None:
    """Compara o resultado de cada instrução com o modelo."""
    values = pseudo_random(23, 3 * PAIRS, 32)
    for instr in INSTRUCTIONS:
        slow = instr.name in SLOW
        for i in range(PAIRS):
            operands = (values[3 * i], values[3 * i + 1], values[3 * i + 2])
            second = drive(dut, instr, operands)
            await Timer(1, unit="ns")
            want = instr.spec(operands[0], second)
            label = f"{instr.name} {operands[0]:#x} {second:#x}"
            check_equal(
                int(dut.o_slow.value if slow else dut.o_fast.value),
                want,
                label,
            )
            check_equal(
                int(dut.o_fast.value if slow else dut.o_slow.value), 0, label
            )
            check_equal(int(dut.o_is_slow.value), int(slow), label)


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
            label = f"unit {unit} op {op}"
            check_equal(int(dut.o_fast.value), 0, label)
            check_equal(int(dut.o_slow.value), 0, label)
            check_equal(int(dut.o_is_slow.value), 0, label)
