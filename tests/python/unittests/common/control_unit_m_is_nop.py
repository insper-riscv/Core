"""Testes da control_unit base diante da extensão M.

A control_unit base não conhece a extensão M: uma instrução M é um NOP.

A extensão M a reivindica em M/m_decode (testado em m_decode.py); sem
ela (o perfil rv32i) a instrução passa sem efeito.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.common.control_unit import build_instruction
from tests.python.unittests.dut import Dut, signal

OP_R = 0b0110011
CONTROL_OUTPUTS = (
    "o_sel_pc4_alu",
    "o_ext_imm_op",
    "o_wb_sel",
    "o_dec.we_rd",
    "o_ext_dmem_op",
    "o_sel_rs2_imm",
    "o_dec.sel_pc_rs1",
    "o_dec.op",
    "o_we_dmem",
    "o_re_dmem",
    "o_en_dmem",
)


@cocotb.test()
async def test_m_instructions_are_nops(dut: Dut) -> None:
    """Verifica que as instruções M são NOPs.

    Todo funct3 com funct7 = 0000001 deixa as saídas de controle em
    zero.
    """
    for funct3 in range(8):
        dut.i_inst.value = build_instruction(OP_R, funct3, 0b0000001)
        await Timer(1, unit="ns")
        for name in CONTROL_OUTPUTS:
            got = int(signal(dut, name).value)
            check_equal(
                got, 0, f"M funct3={funct3}: {name}={got}, expected NOP (0)"
            )


@cocotb.test()
async def test_base_r_type_still_decodes(dut: Dut) -> None:
    """Verifica que o tipo R base ainda decodifica.

    Add e sub (funct7 = 0000000 / 0100000) ainda escrevem um
    registrador.
    """
    for funct7 in (0b0000000, 0b0100000):
        dut.i_inst.value = build_instruction(OP_R, 0b000, funct7)
        await Timer(1, unit="ns")
        check_equal(int(signal(dut, "o_dec.we_rd").value), 1)
