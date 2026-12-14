"""Testes do zimop_decode.

A extensão Zimop reivindica as 32 codificações de mop.r.n e as 8 de
mop.rr.n (SYSTEM, funct3 = 100) e deixa todo o resto em paz.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal

SYSTEM = 0b1110011
OP_IMM = 0b0010011
ALU_BGEU = 0b11111
RESERVED_FUNCT3 = 0b100


def mop_r(n: int, rd: int = 0, rs1: int = 0) -> int:
    """Codifique mop.r.n (n = 0 a 31).

    Parameters
    ----------
    n : int
        Número da instrução, de 0 a 31.
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador de origem.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (
        (1 << 31)
        | (((n >> 4) & 1) << 30)
        | (((n >> 2) & 3) << 26)
        | (0b0111 << 22)
        | ((n & 3) << 20)
        | (rs1 << 15)
        | (RESERVED_FUNCT3 << 12)
        | (rd << 7)
        | SYSTEM
    )


def mop_rr(n: int, rd: int = 0, rs1: int = 0, rs2: int = 0) -> int:
    """Codifique mop.rr.n (n = 0 a 7).

    Parameters
    ----------
    n : int
        Número da instrução, de 0 a 7.
    rd : int
        Registrador de destino.
    rs1 : int
        Primeiro registrador de origem.
    rs2 : int
        Segundo registrador de origem.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (
        (1 << 31)
        | (((n >> 2) & 1) << 30)
        | ((n & 3) << 26)
        | (1 << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (RESERVED_FUNCT3 << 12)
        | (rd << 7)
        | SYSTEM
    )


async def _outputs(dut: Dut, instr: int):
    dut.i_instr.value = instr
    await Timer(1, unit="ns")
    return tuple(
        int(signal(dut, name).value)
        for name in ("o_dec.claim", "o_dec.we_rd", "o_dec.op", "o_dec.opcode")
    )


@cocotb.test()
async def test_manual_reference_encodings(dut: Dut) -> None:
    """Verifica as codificações de referência do manual.

    mop.r.0 e mop.rr.0 têm as palavras que o manual e o montador GNU
    dão.
    """
    check_equal(mop_r(0), 0x81C04073, "mop.r.0")
    check_equal(mop_rr(0), 0x82004073, "mop.rr.0")
    for word in (0x81C04073, 0x82004073):
        got = await _outputs(dut, word)
        check_equal(got[0], 1, f"{word:#x}: {got}")


@cocotb.test()
async def test_claims_every_mop_r(dut: Dut) -> None:
    """Verifica que todo mop.r.n é reivindicado.

    Os 32 valores de n, com vários rd e rs1, levantam a escrita de
    registrador e a operação da ULA de resultado zero, e escondem o
    opcode SYSTEM.
    """
    for n in range(32):
        for rd, rs1 in ((0, 0), (1, 31), (31, 1), (17, 17)):
            got = await _outputs(dut, mop_r(n, rd, rs1))
            check_equal(got, (1, 1, ALU_BGEU, OP_IMM), f"mop.r.{n}: {got}")


@cocotb.test()
async def test_claims_every_mop_rr(dut: Dut) -> None:
    """Verifica que todo mop.rr.n é reivindicado.

    Os 8 valores de n, com vários rd, rs1 e rs2, são reivindicados.
    """
    for n in range(8):
        for rd, rs1, rs2 in ((0, 0, 0), (1, 31, 30), (31, 1, 2), (9, 9, 9)):
            got = await _outputs(dut, mop_rr(n, rd, rs1, rs2))
            check_equal(got, (1, 1, ALU_BGEU, OP_IMM), f"mop.rr.{n}: {got}")


@cocotb.test()
async def test_leaves_everything_else_alone(dut: Dut) -> None:
    """Verifica que todo o resto é deixado em paz.

    Inverter qualquer bit fixo de qualquer das 40 codificações, outro
    funct3 ou outro opcode desfaz a reivindicação.
    """
    low = [*range(14, 11, -1), *range(6, -1, -1)]
    fixed_r = [31, 29, 28, 24, 23, 22, *low]
    fixed_rr = [31, 29, 28, 25, *low]
    for n in range(32):
        for bit in fixed_r:
            got = await _outputs(dut, mop_r(n) ^ (1 << bit))
            check_equal(got[0], 0, f"mop.r.{n} bit {bit}: {got}")
    for n in range(8):
        for bit in fixed_rr:
            got = await _outputs(dut, mop_rr(n) ^ (1 << bit))
            check_equal(got[0], 0, f"mop.rr.{n} bit {bit}: {got}")
    for instr in (
        0x00000073,  # ecall
        0x00100073,  # ebreak
        0x30200073,  # mret
        0x10500073,  # wfi
        0x30529073,  # csrrw
        0x00000013,  # nop
    ):
        got = await _outputs(dut, instr)
        check_equal(got[0], 0, f"{instr:#x}: {got}")
