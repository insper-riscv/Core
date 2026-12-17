"""Modelo de referência das extensões de manipulação de bits no RV32.

Cada instrução traz a codificação, as extensões que a têm, o código de
operação da unidade dela e a operação segundo o capítulo de manipulação
de bits do manual não privilegiado. Os testes das entidades e do núcleo
comparam o hardware com este modelo, e tests/bitmanip/spike.py compara o
modelo com o Spike.
"""

from collections.abc import Callable, Iterable
from dataclasses import dataclass

MASK32 = 0xFFFFFFFF
XLEN = 32
OP = 0b0110011
OP_IMM = 0b0010011

type Operation = Callable[[int, int], int]


@dataclass(frozen=True)
class Instruction:
    """Uma instrução de manipulação de bits.

    Attributes
    ----------
    name : str
        Mnemônico.
    extensions : frozenset[str]
        Extensões que a têm.
    opcode : int
        ``OP`` ou ``OP_IMM``.
    funct7 : int
        Bits 31 a 25.
    funct3 : int
        Bits 14 a 12.
    rs2 : int or None
        Valor fixo do campo rs2 (bits 24 a 20); ``None`` quando o campo
        é um registrador ou o imediato.
    op : int
        Código de operação da unidade.
    spec : Callable
        Operação sobre rs1 e o segundo operando.
    """

    name: str
    extensions: frozenset[str]
    opcode: int
    funct7: int
    funct3: int
    rs2: int | None
    op: int
    spec: Operation

    @property
    def immediate(self) -> bool:
        """Diz se o segundo operando é o imediato de 5 bits."""
        return self.opcode == OP_IMM and self.rs2 is None

    def encode(self, rd: int, rs1: int, rs2: int = 0) -> int:
        """Codifica a instrução.

        Parameters
        ----------
        rd : int
            Registrador de destino.
        rs1 : int
            Primeiro registrador fonte.
        rs2 : int, optional
            Segundo registrador fonte ou imediato; ignorado quando o
            campo é fixo.

        Returns
        -------
        int
            Palavra da instrução.
        """
        field = rs2 if self.rs2 is None else self.rs2
        return (
            (self.funct7 << 25)
            | (field << 20)
            | (rs1 << 15)
            | (self.funct3 << 12)
            | (rd << 7)
            | self.opcode
        )

    def matches(self, word: int) -> bool:
        """Diz se a palavra é desta instrução.

        Parameters
        ----------
        word : int
            Palavra da instrução.

        Returns
        -------
        bool
            Verdadeiro quando os campos fixos coincidem.
        """
        fixed = (
            word & 0x7F == self.opcode
            and word >> 25 == self.funct7
            and (word >> 12) & 7 == self.funct3
        )
        return fixed and self.rs2 in (None, (word >> 20) & 31)


def signed(value: int) -> int:
    """Lê uma palavra de 32 bits com sinal.

    Parameters
    ----------
    value : int
        Palavra sem sinal.

    Returns
    -------
    int
        O mesmo padrão de bits com sinal.
    """
    return value - (1 << XLEN) if value >> (XLEN - 1) else value


def _rol(a: int, b: int) -> int:
    n = b % XLEN
    return ((a << n) | (a >> (XLEN - n))) & MASK32


def _ror(a: int, b: int) -> int:
    return _rol(a, XLEN - (b % XLEN))


def _clmul(a: int, b: int) -> int:
    product = 0
    for i in range(XLEN):
        if (b >> i) & 1:
            product ^= a << i
    return product


def _clmul_low(a: int, b: int) -> int:
    return _clmul(a, b) & MASK32


def _clmul_reversed(a: int, b: int) -> int:
    return (_clmul(a, b) >> (XLEN - 1)) & MASK32


def _clmul_high(a: int, b: int) -> int:
    return _clmul(a, b) >> XLEN


def _bytes(a: int) -> list[int]:
    return [(a >> (8 * i)) & 0xFF for i in range(4)]


def _word(parts: Iterable[int], width: int = 8) -> int:
    return sum(part << (width * i) for i, part in enumerate(parts))


def _reverse(value: int, width: int) -> int:
    return int(f"{value:0{width}b}"[::-1], 2)


def _zip(a: int, _: int) -> int:
    return sum(
        (((a >> i) & 1) << (2 * i)) | (((a >> (i + 16)) & 1) << (2 * i + 1))
        for i in range(16)
    )


def _unzip(a: int, _: int) -> int:
    low = sum(((a >> (2 * i)) & 1) << i for i in range(16))
    high = sum(((a >> (2 * i + 1)) & 1) << i for i in range(16))
    return low | (high << 16)


def _xperm(width: int) -> Operation:
    lanes = XLEN // width
    mask = (1 << width) - 1

    def permute(a: int, b: int) -> int:
        table = [(a >> (width * i)) & mask for i in range(lanes)]
        picks = [(b >> (width * i)) & mask for i in range(lanes)]
        return _word((table[p] if p < lanes else 0 for p in picks), width)

    return permute


def _sext(width: int) -> Operation:
    def extend(a: int, _: int) -> int:
        value = a & ((1 << width) - 1)
        if value >> (width - 1):
            value -= 1 << width
        return value & MASK32

    return extend


type Code = tuple[int, int, int, int | None]


def _row(
    name: str, extensions: str, code: Code, op: int, spec: Operation
) -> Instruction:
    opcode, funct7, funct3, rs2 = code
    return Instruction(
        name,
        frozenset(extensions.split()),
        opcode,
        funct7,
        funct3,
        rs2,
        op,
        spec,
    )


def _reg(funct7: int, funct3: int, rs2: int | None = None) -> Code:
    return OP, funct7, funct3, rs2


def _imm(funct7: int, funct3: int, rs2: int | None = None) -> Code:
    return OP_IMM, funct7, funct3, rs2


def _bclr(a: int, b: int) -> int:
    return a & ~(1 << (b % XLEN)) & MASK32


def _bext(a: int, b: int) -> int:
    return (a >> (b % XLEN)) & 1


def _binv(a: int, b: int) -> int:
    return a ^ (1 << (b % XLEN))


def _bset(a: int, b: int) -> int:
    return a | (1 << (b % XLEN))


# Campos (opcode, funct7, funct3); o rs2 fixo vem por último.
INSTRUCTIONS = (
    _row("sh1add", "Zba", _reg(0x10, 2), 1, lambda a, b: (a * 2 + b) & MASK32),
    _row("sh2add", "Zba", _reg(0x10, 4), 2, lambda a, b: (a * 4 + b) & MASK32),
    _row("sh3add", "Zba", _reg(0x10, 6), 3, lambda a, b: (a * 8 + b) & MASK32),
    _row(
        "clz", "Zbb", _imm(0x30, 1, 0), 1, lambda a, _: XLEN - a.bit_length()
    ),
    _row(
        "ctz",
        "Zbb",
        _imm(0x30, 1, 1),
        2,
        lambda a, _: (a & -a).bit_length() - 1 if a else XLEN,
    ),
    _row("cpop", "Zbb", _imm(0x30, 1, 2), 3, lambda a, _: a.bit_count()),
    _row("sext.b", "Zbb", _imm(0x30, 1, 4), 4, _sext(8)),
    _row("sext.h", "Zbb", _imm(0x30, 1, 5), 5, _sext(16)),
    _row("zext.h", "Zbb", _reg(0x04, 4, 0), 6, lambda a, _: a & 0xFFFF),
    _row(
        "orc.b",
        "Zbb",
        _imm(0x14, 5, 7),
        7,
        lambda a, _: _word(0xFF if x else 0 for x in _bytes(a)),
    ),
    _row("min", "Zbb", _reg(0x05, 4), 8, lambda a, b: min(a, b, key=signed)),
    _row("minu", "Zbb", _reg(0x05, 5), 9, min),
    _row("max", "Zbb", _reg(0x05, 6), 10, lambda a, b: max(a, b, key=signed)),
    _row("maxu", "Zbb", _reg(0x05, 7), 11, max),
    _row("andn", "Zbb Zbkb", _reg(0x20, 7), 1, lambda a, b: a & ~b & MASK32),
    _row("orn", "Zbb Zbkb", _reg(0x20, 6), 2, lambda a, b: (a | ~b) & MASK32),
    _row("xnor", "Zbb Zbkb", _reg(0x20, 4), 3, lambda a, b: ~(a ^ b) & MASK32),
    _row("rol", "Zbb Zbkb", _reg(0x30, 1), 4, _rol),
    _row("ror", "Zbb Zbkb", _reg(0x30, 5), 5, _ror),
    _row("rori", "Zbb Zbkb", _imm(0x30, 5), 5, _ror),
    _row(
        "rev8",
        "Zbb Zbkb",
        _imm(0x34, 5, 24),
        6,
        lambda a, _: _word(_bytes(a)[::-1]),
    ),
    _row(
        "brev8",
        "Zbkb",
        _imm(0x34, 5, 7),
        7,
        lambda a, _: _word(_reverse(x, 8) for x in _bytes(a)),
    ),
    _row(
        "pack",
        "Zbkb",
        _reg(0x04, 4),
        8,
        lambda a, b: ((b & 0xFFFF) << 16) | (a & 0xFFFF),
    ),
    _row(
        "packh",
        "Zbkb",
        _reg(0x04, 7),
        9,
        lambda a, b: ((b & 0xFF) << 8) | (a & 0xFF),
    ),
    _row("zip", "Zbkb", _imm(0x04, 1, 15), 10, _zip),
    _row("unzip", "Zbkb", _imm(0x04, 5, 15), 11, _unzip),
    _row("bclr", "Zbs", _reg(0x24, 1), 1, _bclr),
    _row("bclri", "Zbs", _imm(0x24, 1), 1, _bclr),
    _row("bext", "Zbs", _reg(0x24, 5), 2, _bext),
    _row("bexti", "Zbs", _imm(0x24, 5), 2, _bext),
    _row("binv", "Zbs", _reg(0x34, 1), 3, _binv),
    _row("binvi", "Zbs", _imm(0x34, 1), 3, _binv),
    _row("bset", "Zbs", _reg(0x14, 1), 4, _bset),
    _row("bseti", "Zbs", _imm(0x14, 1), 4, _bset),
    _row("clmul", "Zbc Zbkc", _reg(0x05, 1), 1, _clmul_low),
    _row("clmulr", "Zbc", _reg(0x05, 2), 2, _clmul_reversed),
    _row("clmulh", "Zbc Zbkc", _reg(0x05, 3), 3, _clmul_high),
    _row("xperm4", "Zbkx", _reg(0x14, 2), 1, _xperm(4)),
    _row("xperm8", "Zbkx", _reg(0x14, 4), 2, _xperm(8)),
)

BY_NAME = {i.name: i for i in INSTRUCTIONS}

# Operandos que acertam os limites de contagem, sinal, índice e posição.
CORNERS = (
    0,
    1,
    2,
    7,
    31,
    32,
    0x80,
    0xFF,
    0x8000,
    0xFFFF,
    0x00010000,
    0x7FFFFFFF,
    0x80000000,
    0x80000001,
    0xFFFFFFFE,
    MASK32,
    0x03020100,
    0x76543210,
    0xFEDCBA98,
    0x12345678,
)


def of_extensions(*extensions: str) -> tuple[Instruction, ...]:
    """Devolve as instruções de um conjunto de extensões.

    Parameters
    ----------
    *extensions : str
        Nomes das extensões.

    Returns
    -------
    tuple[Instruction, ...]
        Instruções de pelo menos uma delas.
    """
    wanted = frozenset(extensions)
    return tuple(i for i in INSTRUCTIONS if i.extensions & wanted)
