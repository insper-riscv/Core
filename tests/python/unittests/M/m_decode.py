"""Testes do módulo m_decode.

A extensão M reivindica as instruções do tipo R com funct7 = 0000001.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.common.control_unit import build_instruction
from tests.python.unittests.dut import Dut, signal

OP_R = 0b0110011
OP_IMM = 0b0010011
OUTPUTS = ("o_dec.claim", "o_dec.we_rd", "o_dec.sel_pc_rs1")


async def _outputs(dut: Dut, instr: int) -> tuple[int, ...]:
    """Aplica a instrução e devolve as saídas de decodificação.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    instr : int
        Palavra da instrução aplicada em ``i_instr``.

    Returns
    -------
    tuple[int, ...]
        Valores de ``OUTPUTS``, na mesma ordem.
    """
    dut.i_instr.value = instr
    await Timer(1, unit="ns")
    return tuple(int(signal(dut, n).value) for n in OUTPUTS)


@cocotb.test()
async def test_claims_every_m_instruction(dut: Dut) -> None:
    """Verifica que toda instrução M é reivindicada.

    MUL..REMU (todos os funct3 de funct7 = 0000001) levantam as três
    saídas.
    """
    for funct3 in range(8):
        got = await _outputs(dut, build_instruction(OP_R, funct3, 0b0000001))
        check_equal(got, (1, 1, 1), f"funct3={funct3}: {got}")


@cocotb.test()
async def test_leaves_everything_else_alone(dut: Dut) -> None:
    """Verifica que o resto das instruções é deixado em paz.

    R-type base, outros funct7 e outros opcodes: todas as saídas em
    zero.
    """
    cases = [
        (OP_R, 0b000, 0b0000000),  # add
        (OP_R, 0b000, 0b0100000),  # sub
        (OP_R, 0b101, 0b0100000),  # sra
        (
            OP_IMM,
            0b000,
            0b0000001,
        ),  # addi cujos bits do imediato parecem funct7 = 1
        (0b0000011, 0b010, 0b0000001),  # lw
        (0b0100011, 0b010, 0b0000001),  # sw
        (0b1100011, 0b000, 0b0000001),  # beq
    ]
    for opcode, funct3, funct7 in cases:
        got = await _outputs(dut, build_instruction(opcode, funct3, funct7))
        check_equal(
            got, (0, 0, 0), f"{opcode:07b}/{funct3}/{funct7:07b}: {got}"
        )
