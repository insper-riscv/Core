"""Testes de ExtenderImm."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import Prng, check_equal, log_info
from tests.python.unittests.dut import Dut

RNG = Prng(25)

# Constantes (iguais às do pacote VHDL)
OPEXIMM_U = 0b000
OPEXIMM_I = 0b001
OPEXIMM_I_SHAMT = 0b010
OPEXIMM_J = 0b011
OPEXIMM_S = 0b100
OPEXIMM_B = 0b101


# === Helpers ===
def sext(val: int, bits: int, width: int = 32) -> int:
    """Estenda o sinal de 'bits' para 'width' bits.

    Parameters
    ----------
    val : int
        Valor a estender.
    bits : int
        Largura de origem em bits.
    width : int
        Largura de destino em bits.

    Returns
    -------
    int
        Valor com o sinal estendido, sem sinal em 'width' bits.
    """
    mask = (1 << bits) - 1
    val &= mask
    if val & (1 << (bits - 1)):
        val -= 1 << bits
    return val & ((1 << width) - 1)


def zext(val: int, bits: int, _width: int = 32) -> int:
    """Estenda com zeros de 'bits' para 'width' bits.

    Parameters
    ----------
    val : int
        Valor a estender.
    bits : int
        Largura de origem em bits.
    _width : int
        Largura de destino em bits (não usada).

    Returns
    -------
    int
        Valor com os 'bits' baixos de val.
    """
    mask = (1 << bits) - 1
    return val & mask


async def apply_and_check(
    dut: Dut, op: int, inp: int, expected: int, name: str
) -> None:
    """Aplique a entrada e confira o imediato estendido.

    Parameters
    ----------
    dut : Dut
        Dispositivo sob teste.
    op : int
        Código do tipo de imediato.
    inp : int
        Campos da instrução aplicados na entrada.
    expected : int
        Imediato esperado.
    name : str
        Nome do caso, usado nas mensagens.
    """
    dut.i_instr.value = inp & ((1 << len(dut.i_instr)) - 1)
    dut.i_op.value = op
    await Timer(1, "ns")

    got = int(dut.o_imm.value)
    check_equal(
        got,
        expected,
        f"{name} falhou: input={inp:#09x}, esperado={expected:#010x}, "
        f"obtido={got:#010x}",
    )
    log_info(f"{name} OK: in={inp:#09x} out={got:#010x}")


@cocotb.test()
async def u(dut: Dut) -> None:
    """Testa extensão U-type (instr[31:12] << 12)."""
    inp = RNG.getrandbits(25)
    upper = (inp >> 5) & ((1 << 20) - 1)
    expected = (upper << 12) & 0xFFFFFFFF
    await apply_and_check(dut, OPEXIMM_U, inp, expected, "U-type")


@cocotb.test()
async def i(dut: Dut) -> None:
    """Testa extensão I-type (sext(instr[31:20]))."""
    inp = RNG.getrandbits(25)
    imm12 = (inp >> 13) & 0xFFF
    expected = sext(imm12, 12)
    await apply_and_check(dut, OPEXIMM_I, inp, expected, "I-type")


@cocotb.test()
async def i_shamt(dut: Dut) -> None:
    """Testa extensão I-shamt (zext(instr[24:20]))."""
    inp = RNG.getrandbits(25)
    shamt = (inp >> 13) & 0x1F
    expected = zext(shamt, 5)
    await apply_and_check(dut, OPEXIMM_I_SHAMT, inp, expected, "I-shamt")


@cocotb.test()
async def jal(dut: Dut) -> None:
    """Testa extensão JAL-type (sext(offset))."""
    inp = RNG.getrandbits(25)
    imm20 = (inp >> 24) & 0x1
    imm10_1 = (inp >> 14) & 0x3FF
    imm11 = (inp >> 13) & 0x1
    imm19_12 = (inp >> 5) & 0xFF
    offset = (imm20 << 20) | (imm19_12 << 12) | (imm11 << 11) | (imm10_1 << 1)
    expected = sext(offset, 21)
    await apply_and_check(dut, OPEXIMM_J, inp, expected, "JAL")


@cocotb.test()
async def jalr(dut: Dut) -> None:
    """Testa extensão JALR-type (sext(instr[31:20]))."""
    inp = RNG.getrandbits(25)
    imm12 = (inp >> 13) & 0xFFF
    expected = sext(imm12, 12)
    await apply_and_check(dut, OPEXIMM_I, inp, expected, "JALR")


@cocotb.test()
async def s(dut: Dut) -> None:
    """Testa extensão S-type (sext(instr[31:25] & instr[11:7]))."""
    inp = RNG.getrandbits(25)
    imm_high = (inp >> 18) & 0x7F
    imm_low = inp & 0x1F
    imm12 = (imm_high << 5) | imm_low
    expected = sext(imm12, 12)
    await apply_and_check(dut, OPEXIMM_S, inp, expected, "S-type")
