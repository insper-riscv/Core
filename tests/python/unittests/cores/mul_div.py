"""Testes da extensão M no núcleo inteiro.

Cobre toda operação, operandos de borda e resultados encadeados por
forwarding.

Cada par (a, b) executa as oito operações do RV32M em sequência, de modo
que as instruções M se seguem sem intervalo, e depois um MUL cujo
resultado um REM usa em seguida.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    jal_self,
    lui,
    r_type,
    sw,
)
from tests.python.unittests.dut import Dut

LOWER_SIGN = 0x800

MASK = 0xFFFFFFFF
PAIRS = (
    (7, 3),
    (-7 & MASK, 3),
    (7, -3 & MASK),
    (0x80000000, MASK),
    (0x12345678, 0),
    (MASK, MASK),
    (100000, 70000),
    (0x80000000, 2),
)
DONE_OFFSET = DONE_ADDR - DATA_BASE
OPS = ("mul", "mulh", "mulhsu", "mulhu", "div", "divu", "rem", "remu")


def li(rd: int, value: int) -> list[int]:
    """Monta lui + addi para uma constante de 32 bits.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    value : int
        Constante de 32 bits.

    Returns
    -------
    list[int]
        As duas instruções codificadas.
    """
    upper = ((value + 0x800) >> 12) & 0xFFFFF
    lower = (value - (upper << 12)) & 0xFFF
    return [
        lui(rd, upper),
        addi(rd, rd, lower - 0x1000 if lower >= LOWER_SIGN else lower),
    ]


def signed(x: int) -> int:
    """Interpreta um valor de 32 bits como inteiro com sinal.

    Parameters
    ----------
    x : int
        Valor de 32 bits sem sinal.

    Returns
    -------
    int
        O valor em complemento de dois.
    """
    return x - (1 << 32) if x >> 31 else x


MULTIPLY_OPS = ("mul", "mulh", "mulhsu", "mulhu")


def _multiply(op: str, a: int, b: int) -> int:
    """Devolve o resultado da multiplicação, em 32 bits.

    Parameters
    ----------
    op : str
        Operação de multiplicação.
    a : int
        Primeiro operando.
    b : int
        Segundo operando.

    Returns
    -------
    int
        O resultado de 32 bits.
    """
    sa, sb = signed(a), signed(b)
    product = {
        "mul": a * b,
        "mulh": (sa * sb) >> 32,
        "mulhsu": (sa * b) >> 32,
        "mulhu": (a * b) >> 32,
    }[op]
    return product & MASK


def _divide(op: str, a: int, b: int) -> int:
    """Devolve o resultado da divisão, em 32 bits.

    Parameters
    ----------
    op : str
        Operação de divisão ou resto.
    a : int
        Dividendo.
    b : int
        Divisor.

    Returns
    -------
    int
        O resultado de 32 bits.
    """
    if b == 0:
        return MASK if op in ("div", "divu") else a
    if op in ("divu", "remu"):
        return (a // b if op == "divu" else a % b) & MASK
    return _divide_signed(op, signed(a), signed(b))


def _divide_signed(op: str, sa: int, sb: int) -> int:
    """Devolve o resultado de uma divisão com sinal, divisor não nulo.

    Parameters
    ----------
    op : str
        Operação ``div`` ou ``rem``.
    sa : int
        Dividendo com sinal.
    sb : int
        Divisor com sinal, diferente de zero.

    Returns
    -------
    int
        O resultado de 32 bits.
    """
    if sa == -(1 << 31) and sb == -1:
        return 0x80000000 if op == "div" else 0
    quotient = abs(sa) // abs(sb)
    if (sa < 0) != (sb < 0):
        quotient = -quotient
    return (quotient if op == "div" else sa - quotient * sb) & MASK


def model(op: str, a: int, b: int) -> int:
    """Devolve o resultado RV32M da operação, como padrão de 32 bits.

    Parameters
    ----------
    op : str
        Uma das operações de ``OPS``.
    a : int
        Primeiro operando.
    b : int
        Segundo operando.

    Returns
    -------
    int
        O resultado de 32 bits.
    """
    if op in MULTIPLY_OPS:
        return _multiply(op, a, b)
    return _divide(op, a, b)


FUNCT3 = {op: i for i, op in enumerate(OPS)}


def m_op(op: str, rd: int, rs1: int, rs2: int) -> int:
    """Codifica uma instrução da extensão M.

    Parameters
    ----------
    op : str
        Uma das operações de ``OPS``.
    rd : int
        Registrador de destino.
    rs1 : int
        Primeiro registrador de origem.
    rs2 : int
        Segundo registrador de origem.

    Returns
    -------
    int
        A instrução codificada.
    """
    return r_type(rd, FUNCT3[op], rs1, rs2, 1)


def build() -> tuple[list[int], dict[int, int]]:
    """Monta o programa e a memória esperada.

    Returns
    -------
    tuple[list[int], dict[int, int]]
        O programa e o valor esperado em cada endereço da memória de
        dados.
    """
    program = [addi(0, 0, 0), lui(7, DATA_BASE >> 12)]
    expected: dict[int, int] = {}
    offset = 0
    for a, b in PAIRS:
        program += li(1, a) + li(2, b)
        for op in OPS:
            program += [m_op(op, 3, 1, 2), sw(3, 7, offset)]
            expected[DATA_BASE + offset] = model(op, a, b)
            offset += 4
        # o REM lê o resultado do MUL da instrução logo antes dele
        program += [
            m_op("mul", 4, 1, 2),
            m_op("rem", 5, 4, 2),
            sw(5, 7, offset),
        ]
        expected[DATA_BASE + offset] = model("rem", model("mul", a, b), b)
        offset += 4
    check_true(offset < DONE_OFFSET)
    program += [addi(14, 0, 1), sw(14, 7, DONE_OFFSET), jal_self()]
    return program, expected


@cocotb.test()
async def test_every_operation(dut: Dut) -> None:
    """Verifica cada operação.

    As oito operações do RV32M em operandos de borda, com e sem
    forwarding.
    """
    program, expected = build()
    dmem = await run_program(dut, program, max_cycles=20000)
    for addr, want in expected.items():
        check_equal(
            dmem.get(addr),
            want,
            f"dmem[0x{addr:08X}] = {dmem.get(addr, 0):#x}, expected {want:#x}",
        )
