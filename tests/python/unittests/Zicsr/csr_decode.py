"""Testes do csr_decode.

O Zicsr reivindica a classe SYSTEM; funct3 diferente de 000 e 100 são
acessos a CSR.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal

OP_SYSTEM = 0b1110011
# Primeiro funct3 das formas imediatas, que não leem rs1
FIRST_IMMEDIATE = 0b100
OUTPUTS = ("o_dec.claim", "o_dec.we_rd", "o_dec.uses_rs1")


def _instr(
    opcode: int, funct3: int, csr: int = 0x300, rd: int = 1, rs1: int = 2
):
    return (csr << 20) | (rs1 << 15) | (funct3 << 12) | (rd << 7) | opcode


async def _outputs(dut: Dut, instr: int):
    dut.i_instr.value = instr
    await Timer(1, unit="ns")
    return tuple(int(signal(dut, n).value) for n in OUTPUTS)


@cocotb.test()
async def test_claims_every_csr_instruction(dut: Dut) -> None:
    """Verifica que toda instrução CSR é reivindicada.

    CSRRW, CSRRS, CSRRC e as três formas imediatas escrevem rd; só as
    três primeiras leem rs1.
    """
    for funct3 in (0b001, 0b010, 0b011, 0b101, 0b110, 0b111):
        got = await _outputs(dut, _instr(OP_SYSTEM, funct3))
        reads = int(funct3 < FIRST_IMMEDIATE)
        check_equal(got, (1, 1, reads), f"funct3={funct3:03b}: {got}")


@cocotb.test()
async def test_other_system_instructions_are_not_claimed(dut: Dut) -> None:
    """Verifica que as outras instruções SYSTEM não são do Zicsr.

    ECALL, EBREAK, MRET, WFI (funct3 = 000) são do RV32I, e o funct3 =
    100 é de outra extensão.
    """
    cases = [
        _instr(OP_SYSTEM, 0b000, csr=0x000, rd=0, rs1=0),  # ecall
        _instr(OP_SYSTEM, 0b000, csr=0x001, rd=0, rs1=0),  # ebreak
        _instr(OP_SYSTEM, 0b000, csr=0x302, rd=0, rs1=0),  # mret
        _instr(OP_SYSTEM, 0b000, csr=0x105, rd=0, rs1=0),  # wfi
        _instr(OP_SYSTEM, 0b100),
    ]
    for instr in cases:
        got = await _outputs(dut, instr)
        check_equal(got, (0, 0, 0), f"{instr:#010x}: {got}")


@cocotb.test()
async def test_leaves_everything_else_alone(dut: Dut) -> None:
    """Verifica que os outros opcodes deixam todas as saídas em zero."""
    cases = [
        _instr(0b0110011, 0b001),  # sll
        _instr(0b0010011, 0b001),  # slli
        _instr(0b0001111, 0b001),  # fence.i
    ]
    for instr in cases:
        got = await _outputs(dut, instr)
        check_equal(got, (0, 0, 0), f"{instr:#010x}: {got}")
