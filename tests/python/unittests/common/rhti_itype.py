"""Testes de rhti_itype: o tipo de cada instrução retirada."""

from itertools import product

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import classify

# Opcodes de desvio, jal, jalr, lui, auipc, OP-IMM e SYSTEM.
OPCODES = (0x63, 0x6F, 0x67, 0x37, 0x17, 0x13, 0x73)
# mret, sret, mnret, ecall e nop.
FIXED = (0x30200073, 0x10200073, 0x70200073, 0x00000073, 0x00000013)
REGISTERS = (0, 1, 2, 5, 6, 31)
FUNCT3 = (0, 1, 2)
IMMEDIATES = (0x000, 0x302, 0x702)
SETTLE_NS = 1


def _words() -> list[int]:
    """Combina opcodes, registradores, funct3 e imediatos."""
    fields = product(OPCODES, REGISTERS, FUNCT3, REGISTERS, IMMEDIATES)
    return [
        *FIXED,
        *(
            opcode | rd << 7 | funct3 << 12 | rs1 << 15 | imm << 20
            for opcode, rd, funct3, rs1, imm in fields
        ),
    ]


@cocotb.test()
async def test_instruction_types(dut: Dut) -> None:
    """Verifica o itype, o destino de lui e auipc e a base do jalr."""
    for index, word in enumerate(_words()):
        taken = index & 1
        dut.i_insn.value = word
        dut.i_full.value = word
        dut.i_taken.value = taken
        await Timer(SETTLE_NS, unit="ns")
        itype, upper, base = classify(word, bool(taken))
        check_equal(int(dut.o_itype.value), itype, f"itype de {word:#010x}")
        check_equal(
            int(dut.o_upper.value),
            int(upper >= 0),
            f"upper de {word:#010x}",
        )
        if upper >= 0:
            check_equal(int(dut.o_rd.value), upper, f"rd de {word:#010x}")
        if base >= 0:
            check_equal(int(dut.o_rs1.value), base, f"rs1 de {word:#010x}")
