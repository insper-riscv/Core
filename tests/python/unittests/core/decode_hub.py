"""Testes do decode_hub.

Com toda extensão que tem decodificador ligada, percorre opcode, funct3
e funct7 e confere que no máximo um decodificador reivindica cada
palavra, e que a junção dos records diz a unidade certa.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.common.control_unit import build_instruction
from tests.python.unittests.dut import Dut, signal

# Bits de o_claims, um por decodificador
CLAIM_BASE, CLAIM_M, CLAIM_ZICOND, CLAIM_ZIMOP = 1, 2, 4, 8
CLAIM_CSR, CLAIM_FENCEI = 16, 32
CLAIM_ZBA, CLAIM_ZBB, CLAIM_ZBS = 64, 128, 256
CLAIM_ZBKB, CLAIM_ZBC, CLAIM_ZBKX = 512, 1024, 2048
ALL_CLAIMS = 0xFFF
# Bits do campo unit do record
UNIT_ALU, UNIT_MULDIV, UNIT_CSR, UNIT_ZICOND, UNIT_FENCEI = 1, 2, 4, 8, 16
UNIT_ZBA, UNIT_ZBB, UNIT_ZBS, UNIT_ZBKB, UNIT_ZBC, UNIT_ZBKX = (
    32,
    64,
    128,
    256,
    512,
    1024,
)
ALU_ADD = 0b00000
ALU_BGEU = 0b11111
OP_IMM = 0b0010011


async def _apply(dut: Dut, instr: int) -> None:
    """Apresenta a instrução e espera a lógica assentar.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    instr : int
        Palavra da instrução.
    """
    dut.i_instr.value = instr
    await Timer(1, unit="ns")


def _field(dut: Dut, name: str) -> int:
    """Lê um campo do record de saída.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    name : str
        Nome do campo.

    Returns
    -------
    int
        Valor do campo.
    """
    return int(signal(dut, f"o_dec.{name}").value)


@cocotb.test()
async def test_no_instruction_has_two_owners(dut: Dut) -> None:
    """Percorre o espaço de codificação atrás de dois claims.

    Os campos de registrador ficam em zero, com o que as dicas também
    são exercitadas pelo rs2 nos bits baixos do funct7.
    """
    seen = 0
    for opcode in range(128):
        for funct3 in range(8):
            for funct7 in range(128):
                await _apply(dut, build_instruction(opcode, funct3, funct7))
                claims = int(dut.o_claims.value)
                seen |= claims
                check_equal(
                    claims & (claims - 1),
                    0,
                    f"{opcode:07b}/{funct3}/{funct7:07b}: {claims:012b}",
                )
                check_equal(_field(dut, "claim"), int(claims != 0))
    check_equal(seen, ALL_CLAIMS, f"decodificadores exercitados: {seen:012b}")


@cocotb.test()
async def test_the_record_names_the_unit(dut: Dut) -> None:
    """Verifica unidade, operação e registradores de cada dono."""
    cases = (
        # instrução, claim, unit, we_rd, uses_rs1, uses_rs2
        (0x003100B3, CLAIM_BASE, UNIT_ALU, 1, 1, 1),  # add x1, x2, x3
        (0x023100B3, CLAIM_M, UNIT_MULDIV, 1, 1, 1),  # mul x1, x2, x3
        (0x0E3150B3, CLAIM_ZICOND, UNIT_ZICOND, 1, 1, 1),  # czero.eqz
        (0x300110F3, CLAIM_CSR, UNIT_CSR, 1, 1, 0),  # csrrw
        (0x300150F3, CLAIM_CSR, UNIT_CSR, 1, 0, 0),  # csrrwi
        (0x81C040F3, CLAIM_ZIMOP, UNIT_ALU, 1, 0, 0),  # mop.r.0 x1
        (0x0000100F, CLAIM_FENCEI, UNIT_FENCEI, 0, 0, 0),  # fence.i
        (0x203120B3, CLAIM_ZBA, UNIT_ZBA, 1, 1, 1),  # sh1add x1, x2, x3
        (0x60011093, CLAIM_ZBB, UNIT_ZBB, 1, 1, 0),  # clz x1, x2
        (0x0A3140B3, CLAIM_ZBB, UNIT_ZBB, 1, 1, 1),  # min x1, x2, x3
        (0x483110B3, CLAIM_ZBS, UNIT_ZBS, 1, 1, 1),  # bclr x1, x2, x3
        (0x48311093, CLAIM_ZBS, UNIT_ZBS, 1, 1, 0),  # bclri x1, x2, 3
        (0x403170B3, CLAIM_ZBKB, UNIT_ZBKB, 1, 1, 1),  # andn x1, x2, x3
        (0x08F11093, CLAIM_ZBKB, UNIT_ZBKB, 1, 1, 0),  # zip x1, x2
        (0x0A3110B3, CLAIM_ZBC, UNIT_ZBC, 1, 1, 1),  # clmul x1, x2, x3
        (0x283120B3, CLAIM_ZBKX, UNIT_ZBKX, 1, 1, 1),  # xperm4 x1, x2, x3
    )
    names = ("unit", "we_rd", "uses_rs1", "uses_rs2")
    for instr, claims, *want in cases:
        await _apply(dut, instr)
        check_equal(int(dut.o_claims.value), claims, f"{instr:#010x}")
        got = [_field(dut, name) for name in names]
        check_equal(got, want, f"{instr:#010x}: {got}")


@cocotb.test()
async def test_only_alu_decoders_steer_the_alu_select(dut: Dut) -> None:
    """Verifica a operação que comanda a seleção do resultado.

    O Zimop troca a operação da ULA e o opcode; o Zicond põe o código
    dele em op, sem mexer na seleção da ULA.
    """
    await _apply(dut, 0x81C040F3)  # mop.r.0 x1
    check_equal(_field(dut, "op"), ALU_BGEU)
    check_equal(int(dut.o_alu_sel_op.value), ALU_BGEU)
    check_equal(_field(dut, "opcode"), OP_IMM)
    await _apply(dut, 0x0E3150B3)  # czero.eqz x1, x2, x3
    check_equal(_field(dut, "op"), 0b01100)
    check_equal(int(dut.o_alu_sel_op.value), ALU_ADD)


@cocotb.test()
async def test_hints_do_not_write(dut: Dut) -> None:
    """Verifica que as dicas são do RV32I e não escrevem registrador."""
    for word in (0x00200033, 0x0100000F):  # ntl.p1 e pause
        await _apply(dut, word)
        check_equal(int(dut.o_claims.value), CLAIM_BASE, f"{word:#010x}")
        check_equal(_field(dut, "hint"), 1, f"{word:#010x}")
        check_equal(_field(dut, "we_rd"), 0, f"{word:#010x}")
