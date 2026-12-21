"""Modelo de referência da expansão das instruções de 16 bits em RV32.

Escrito a partir das tabelas do manual (capítulos C e Zc*), sem olhar o
VHDL, para o teste do ``zc_decompressor`` comparar as 49152 palavras de
16 bits.
"""

from dataclasses import dataclass

ILLEGAL = 0xFFFFFFFF
LOAD, STORE, OP_IMM, OP = 0b0000011, 0b0100011, 0b0010011, 0b0110011
OPCODE_MASK = 0x7F
LUI, BRANCH, JALR, JAL = 0b0110111, 0b1100011, 0b1100111, 0b1101111
EBREAK, NOP, SP, RA = 0x00100073, 0x00000013, 2, 1


@dataclass(frozen=True)
class Extensions:
    """Extensões que mudam a expansão.

    Attributes
    ----------
    zcb : bool
        Zcb presente.
    zcmop : bool
        Zcmop presente.
    mul : bool
        Zmmul presente (c.mul).
    zbb : bool
        Zbb presente (c.sext.b, c.zext.h, c.sext.h).
    zclsd : bool
        Zclsd presente (c.ld, c.sd, c.ldsp, c.sdsp).
    """

    zcb: bool = False
    zcmop: bool = False
    mul: bool = False
    zbb: bool = False
    zclsd: bool = False


def _bits(value: int, high: int, low: int) -> int:
    """Devolva os bits ``high`` a ``low`` de ``value``.

    Parameters
    ----------
    value : int
        Palavra de origem.
    high : int
        Bit mais alto.
    low : int
        Bit mais baixo.

    Returns
    -------
    int
        Campo extraído.
    """
    return (value >> low) & ((1 << (high - low + 1)) - 1)


def _scatter(value: int, fields: dict[int, int]) -> int:
    """Monte um imediato a partir de bits espalhados.

    Parameters
    ----------
    value : int
        Instrução de 16 bits.
    fields : dict[int, int]
        {bit da instrução: bit do imediato}.

    Returns
    -------
    int
        Imediato montado, sem sinal.
    """
    return sum(
        ((value >> source) & 1) << target for source, target in fields.items()
    )


def _signed(value: int, width: int) -> int:
    """Interprete ``value`` de ``width`` bits em complemento de dois.

    Parameters
    ----------
    value : int
        Campo sem sinal.
    width : int
        Largura em bits.

    Returns
    -------
    int
        Valor com sinal.
    """
    return value - (1 << width) if value >> (width - 1) else value


def enc_r(funct7: int, rs2: int, rs1: int, funct3: int, rd: int) -> int:
    """Codifique o formato R com o opcode OP.

    Parameters
    ----------
    funct7 : int
        Campo funct7.
    rs2 : int
        Segundo fonte.
    rs1 : int
        Primeiro fonte.
    funct3 : int
        Campo funct3.
    rd : int
        Destino.

    Returns
    -------
    int
        Instrução de 32 bits.
    """
    return (
        (funct7 << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (funct3 << 12)
        | (rd << 7)
        | OP
    )


def with_opcode(word: int, opcode: int) -> int:
    """Troque o opcode de uma instrução de 32 bits.

    Parameters
    ----------
    word : int
        Instrução com o opcode OP, como ``enc_r`` a codifica.
    opcode : int
        Opcode novo.

    Returns
    -------
    int
        A instrução com o opcode trocado.
    """
    return (word & ~OPCODE_MASK) | opcode


def enc_i(
    imm: int, rs1: int, funct3: int, rd: int, opcode: int = OP_IMM
) -> int:
    """Codifique o formato I.

    Parameters
    ----------
    imm : int
        Imediato, com ou sem sinal.
    rs1 : int
        Fonte.
    funct3 : int
        Campo funct3.
    rd : int
        Destino.
    opcode : int
        Opcode.

    Returns
    -------
    int
        Instrução de 32 bits.
    """
    return (
        ((imm & 0xFFF) << 20)
        | (rs1 << 15)
        | (funct3 << 12)
        | (rd << 7)
        | opcode
    )


def enc_s(imm: int, rs2: int, rs1: int, funct3: int) -> int:
    """Codifique um store.

    Parameters
    ----------
    imm : int
        Deslocamento.
    rs2 : int
        Registrador gravado.
    rs1 : int
        Base.
    funct3 : int
        Largura.

    Returns
    -------
    int
        Instrução de 32 bits.
    """
    return with_opcode(
        enc_r(_bits(imm, 11, 5), rs2, rs1, funct3, imm & 31), STORE
    )


def _jal(imm: int, rd: int) -> int:
    """Codifique ``jal``.

    Parameters
    ----------
    imm : int
        Deslocamento com sinal.
    rd : int
        Registrador de ligação.

    Returns
    -------
    int
        Instrução de 32 bits.
    """
    word = (
        ((imm >> 20) & 1) << 31
        | _bits(imm, 10, 1) << 21
        | ((imm >> 11) & 1) << 20
    )
    return word | _bits(imm, 19, 12) << 12 | (rd << 7) | JAL


def _branch(imm: int, rs1: int, funct3: int) -> int:
    """Codifique um desvio contra x0.

    Parameters
    ----------
    imm : int
        Deslocamento com sinal.
    rs1 : int
        Registrador comparado.
    funct3 : int
        Condição.

    Returns
    -------
    int
        Instrução de 32 bits.
    """
    word = (
        ((imm >> 12) & 1) << 31
        | _bits(imm, 10, 5) << 25
        | (rs1 << 15)
        | (funct3 << 12)
    )
    return word | _bits(imm, 4, 1) << 8 | ((imm >> 11) & 1) << 7 | BRANCH


def _jump_offset(c: int) -> int:
    """Devolva o deslocamento de ``c.j`` e ``c.jal``.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.

    Returns
    -------
    int
        Deslocamento com sinal.
    """
    fields = {
        12: 11,
        11: 4,
        10: 9,
        9: 8,
        8: 10,
        7: 6,
        6: 7,
        5: 3,
        4: 2,
        3: 1,
        2: 5,
    }
    return _signed(_scatter(c, fields), 12)


def _zcb_memory(c: int) -> int:
    """Expanda as formas de memória do Zcb.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.

    Returns
    -------
    int
        Instrução de 32 bits ou ``ILLEGAL``.
    """
    group, rs1, reg = _bits(c, 12, 10), 8 + _bits(c, 9, 7), 8 + _bits(c, 4, 2)
    byte = _scatter(c, {6: 0, 5: 1})
    half = _scatter(c, {5: 1})
    if group == 0:
        return enc_i(byte, rs1, 4, reg, LOAD)
    if group == 1:
        return enc_i(half, rs1, 1 if _bits(c, 6, 6) else 5, reg, LOAD)
    if group == 2:
        return enc_s(byte, reg, rs1, 0)
    if group == 3 and not _bits(c, 6, 6):
        return enc_s(half, reg, rs1, 1)
    return ILLEGAL


def _quadrant0(c: int, ext: Extensions) -> int:
    """Expanda o quadrante 0.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.
    ext : Extensions
        Extensões ligadas.

    Returns
    -------
    int
        Instrução de 32 bits ou ``ILLEGAL``.
    """
    funct3, rs1, reg = c >> 13, 8 + _bits(c, 9, 7), 8 + _bits(c, 4, 2)
    word = _scatter(c, {12: 5, 11: 4, 10: 3, 6: 2, 5: 6})
    if funct3 == 0:
        imm = _scatter(c, {12: 5, 11: 4, 10: 9, 9: 8, 8: 7, 7: 6, 6: 2, 5: 3})
        return enc_i(imm, SP, 0, reg) if imm else ILLEGAL
    if funct3 == 2:
        return enc_i(word, rs1, 2, reg, LOAD)
    if funct3 == 6:
        return enc_s(word, reg, rs1, 2)
    return _optional0(c, ext)


def _optional0(c: int, ext: Extensions) -> int:
    """Expanda as formas do quadrante 0 que dependem de uma extensão.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.
    ext : Extensions
        Extensões ligadas.

    Returns
    -------
    int
        Instrução de 32 bits ou ``ILLEGAL``.
    """
    funct3, rs1, reg = c >> 13, 8 + _bits(c, 9, 7), 8 + _bits(c, 4, 2)
    if funct3 == 4 and ext.zcb:
        return _zcb_memory(c)
    if funct3 not in (3, 7) or not ext.zclsd:
        return ILLEGAL
    imm = _scatter(c, {12: 5, 11: 4, 10: 3, 6: 7, 5: 6})
    if funct3 == 3:
        return enc_i(imm, rs1, 3, reg, LOAD)
    return enc_s(imm, reg, rs1, 3)


def _unary(c: int, rd: int, ext: Extensions) -> int:
    """Expanda as operações de um operando do Zcb.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.
    rd : int
        Registrador de origem e destino.
    ext : Extensions
        Extensões ligadas.

    Returns
    -------
    int
        Instrução de 32 bits ou ``ILLEGAL``.
    """
    group = _bits(c, 4, 2)
    if group == 0:
        return enc_i(0xFF, rd, 7, rd)
    if group == 5:
        return enc_i(-1, rd, 4, rd)
    if ext.zbb and group == 1:
        return with_opcode(enc_r(0x30, 4, rd, 1, rd), OP_IMM)
    if ext.zbb and group == 3:
        return with_opcode(enc_r(0x30, 5, rd, 1, rd), OP_IMM)
    if ext.zbb and group == 2:
        return enc_r(4, 0, rd, 4, rd)
    return ILLEGAL


def _alu(c: int, ext: Extensions) -> int:
    """Expanda o grupo aritmético do quadrante 1.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.
    ext : Extensions
        Extensões ligadas.

    Returns
    -------
    int
        Instrução de 32 bits ou ``ILLEGAL``.
    """
    group, high = _bits(c, 11, 10), _bits(c, 12, 12)
    rd, rs2, low = 8 + _bits(c, 9, 7), 8 + _bits(c, 4, 2), _bits(c, 6, 2)
    if group == 2:
        return enc_i(_signed(high << 5 | low, 6), rd, 7, rd)
    if group < 2:
        return (
            ILLEGAL
            if high
            else with_opcode(enc_r(0x20 * group, low, rd, 5, rd), OP_IMM)
        )
    kind = _bits(c, 6, 5)
    if not high:
        funct7, funct3 = [(0x20, 0), (0, 4), (0, 6), (0, 7)][kind]
        return enc_r(funct7, rs2, rd, funct3, rd)
    if kind == 2 and ext.zcb and ext.mul:
        return enc_r(1, rs2, rd, 0, rd)
    if kind == 3 and ext.zcb:
        return _unary(c, rd, ext)
    return ILLEGAL


def _lui_group(c: int, rd: int, imm6: int, ext: Extensions) -> int:
    """Expanda ``c.lui``, ``c.addi16sp`` e ``c.mop.n``.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.
    rd : int
        Campo rd.
    imm6 : int
        Imediato de 6 bits com sinal.
    ext : Extensions
        Extensões ligadas.

    Returns
    -------
    int
        Instrução de 32 bits ou ``ILLEGAL``.
    """
    if rd == SP:
        imm = _signed(_scatter(c, {12: 9, 6: 4, 5: 6, 4: 8, 3: 7, 2: 5}), 10)
        return enc_i(imm, SP, 0, SP) if imm else ILLEGAL
    if imm6 == 0:
        return NOP if ext.zcmop and rd % 2 == 1 and rd < 16 else ILLEGAL
    return ((imm6 & 0xFFFFF) << 12) | (rd << 7) | LUI


def _quadrant1(c: int, ext: Extensions) -> int:
    """Expanda o quadrante 1.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.
    ext : Extensions
        Extensões ligadas.

    Returns
    -------
    int
        Instrução de 32 bits ou ``ILLEGAL``.
    """
    funct3, rd = c >> 13, _bits(c, 11, 7)
    imm6 = _signed(_bits(c, 12, 12) << 5 | _bits(c, 6, 2), 6)
    if funct3 in (0, 2):
        return enc_i(imm6, rd if funct3 == 0 else 0, 0, rd)
    if funct3 in (1, 5):
        return _jal(_jump_offset(c), RA if funct3 == 1 else 0)
    if funct3 == 3:
        return _lui_group(c, rd, imm6, ext)
    if funct3 == 4:
        return _alu(c, ext)
    offset = _signed(
        _scatter(c, {12: 8, 11: 4, 10: 3, 6: 7, 5: 6, 4: 2, 3: 1, 2: 5}), 9
    )
    return _branch(offset, 8 + _bits(c, 9, 7), funct3 - 6)


def _jump_register(c: int) -> int:
    """Expanda ``c.jr``, ``c.mv``, ``c.ebreak``, ``c.jalr`` e ``c.add``.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.

    Returns
    -------
    int
        Instrução de 32 bits ou ``ILLEGAL``.
    """
    high, rd, rs2 = _bits(c, 12, 12), _bits(c, 11, 7), _bits(c, 6, 2)
    if rs2:
        return enc_r(0, rs2, rd if high else 0, 0, rd)
    if rd:
        return enc_i(0, rd, 0, RA if high else 0, JALR)
    return EBREAK if high else ILLEGAL


def _pair_stack(c: int, funct3: int, rd: int) -> int:
    """Expanda ``c.ldsp`` e ``c.sdsp``.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.
    funct3 : int
        Campo funct3: 3 para o load e 7 para o store.
    rd : int
        Campo rd.

    Returns
    -------
    int
        Instrução de 32 bits ou ``ILLEGAL``.
    """
    if funct3 == 3:
        imm = _scatter(c, {12: 5, 6: 4, 5: 3, 4: 8, 3: 7, 2: 6})
        return enc_i(imm, SP, 3, rd, LOAD) if rd else ILLEGAL
    imm = _scatter(c, {12: 5, 11: 4, 10: 3, 9: 8, 8: 7, 7: 6})
    return enc_s(imm, _bits(c, 6, 2), SP, 3)


def _quadrant2(c: int, ext: Extensions) -> int:
    """Expanda o quadrante 2.

    Parameters
    ----------
    c : int
        Instrução de 16 bits.
    ext : Extensions
        Extensões ligadas.

    Returns
    -------
    int
        Instrução de 32 bits ou ``ILLEGAL``.
    """
    funct3, rd = c >> 13, _bits(c, 11, 7)
    if funct3 in (3, 7) and ext.zclsd:
        return _pair_stack(c, funct3, rd)
    if funct3 == 0:
        return (
            ILLEGAL
            if _bits(c, 12, 12)
            else with_opcode(enc_r(0, _bits(c, 6, 2), rd, 1, rd), OP_IMM)
        )
    if funct3 == 2:
        imm = _scatter(c, {12: 5, 6: 4, 5: 3, 4: 2, 3: 7, 2: 6})
        return enc_i(imm, SP, 2, rd, LOAD) if rd else ILLEGAL
    if funct3 == 4:
        return _jump_register(c)
    if funct3 == 6:
        imm = _scatter(c, {12: 5, 11: 4, 10: 3, 9: 2, 8: 7, 7: 6})
        return enc_s(imm, _bits(c, 6, 2), SP, 2)
    return ILLEGAL


def expand(word: int, ext: Extensions) -> int:
    """Expanda uma palavra de busca na instrução de 32 bits.

    Parameters
    ----------
    word : int
        Palavra da busca: 32 bits, ou a de 16 bits nos bits baixos.
    ext : Extensions
        Extensões ligadas.

    Returns
    -------
    int
        Instrução de 32 bits equivalente, ou ``ILLEGAL``.
    """
    if word & 3 == 3:
        return word
    half = word & 0xFFFF
    if word & 3 == 0:
        return _quadrant0(half, ext)
    if word & 3 == 1:
        return _quadrant1(half, ext)
    return _quadrant2(half, ext)
