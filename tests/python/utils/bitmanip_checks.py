"""Checagens comuns dos decodificadores e das unidades de bits."""

from collections.abc import Sequence

from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal, pseudo_random
from tests.python.unittests.dut import Dut, signal
from tests.python.utils.bitmanip import (
    CORNERS,
    INSTRUCTIONS,
    OP,
    OP_IMM,
    Instruction,
)


def _words(wanted: Sequence[Instruction]) -> list[int]:
    """Monta as palavras que cercam cada codificação da tabela.

    Parameters
    ----------
    wanted : Sequence[Instruction]
        Instruções do decodificador.

    Returns
    -------
    list[int]
        Cada instrução conhecida, com os vizinhos de um bit nos campos
        fixos, e todo funct7 com todo funct3 nos dois opcodes.
    """
    words: list[int] = []
    for instr in (*INSTRUCTIONS, *wanted):
        word = instr.encode(1, 2, 3)
        words.append(word)
        flips = (*range(7), *range(12, 15), *range(20, 32))
        words.extend(word ^ (1 << bit) for bit in flips)
    for opcode in (OP, OP_IMM):
        for funct7 in range(128):
            for funct3 in range(8):
                word = (funct7 << 25) | (funct3 << 12) | opcode
                words.extend((word, word | (3 << 20), word | (24 << 20)))
    return words


async def check_decoder(
    dut: Dut, wanted: Sequence[Instruction], unit_bit: int
) -> None:
    """Confere que o decodificador reivindica exatamente as instruções.

    Parameters
    ----------
    dut : Dut
        Decodificador sob teste.
    wanted : Sequence[Instruction]
        Instruções que ele deve reivindicar.
    unit_bit : int
        Posição da unidade dele no vetor de unidades.
    """
    for word in _words(wanted):
        dut.i_instr.value = word
        await Timer(1, unit="ns")
        owner = next((i for i in wanted if i.matches(word)), None)
        claim = int(signal(dut, "o_dec.claim").value)
        check_equal(claim, int(owner is not None), f"claim of {word:#010x}")
        unit = int(signal(dut, "o_dec.unit").value)
        check_equal(unit, claim << unit_bit, f"unit of {word:#010x}")
        we_rd = int(signal(dut, "o_dec.we_rd").value)
        check_equal(we_rd, claim, f"we_rd of {word:#010x}")
        if owner is None:
            continue
        op = int(signal(dut, "o_dec.op").value)
        check_equal(op, owner.op, f"op of {owner.name}")
        uses_rs2 = int(signal(dut, "o_dec.uses_rs2").value)
        reads = owner.opcode == OP and owner.rs2 is None
        check_equal(uses_rs2, int(reads), f"uses_rs2 of {owner.name}")


def operands(seed: int, count: int = 300) -> list[tuple[int, int]]:
    """Devolve pares de operandos: os cantos e valores pseudoaleatórios.

    Parameters
    ----------
    seed : int
        Semente.
    count : int, optional
        Quantidade de pares pseudoaleatórios.

    Returns
    -------
    list[tuple[int, int]]
        Pares (rs1, segundo operando).
    """
    pairs = [(a, b) for a in CORNERS for b in CORNERS]
    values = pseudo_random(seed, 2 * count, 32)
    pairs += [(values[2 * i], values[2 * i + 1]) for i in range(count)]
    return pairs


def _result(dut: Dut) -> int:
    """Lê o resultado de uma unidade, com uma ou duas saídas.

    Parameters
    ----------
    dut : Dut
        Unidade sob teste: ``o_result``, ou ``o_fast`` e ``o_slow``, das
        quais uma é zero.

    Returns
    -------
    int
        O resultado.
    """
    if hasattr(dut, "o_result"):
        return int(dut.o_result.value)
    return int(dut.o_fast.value) | int(dut.o_slow.value)


async def check_unit(dut: Dut, wanted: Sequence[Instruction]) -> None:
    """Confere o resultado da unidade contra o modelo.

    Parameters
    ----------
    dut : Dut
        Unidade sob teste, com as portas ``i_op``, ``i_a`` e ``i_b``.
    wanted : Sequence[Instruction]
        Instruções que ela executa.
    """
    pairs = operands(11)
    for instr in wanted:
        for rs1, rs2 in pairs:
            dut.i_op.value = instr.op
            dut.i_a.value = rs1
            dut.i_b.value = rs2
            await Timer(1, unit="ns")
            got = _result(dut)
            want = instr.spec(rs1, rs2)
            check_equal(got, want, f"{instr.name} {rs1:#x} {rs2:#x}")


# Posição, no vetor de unidades, da unidade de cada extensão
UNIT_BITS = {"Zba": 5, "Zbb": 6, "Zbs": 7, "Zbkb": 8, "Zbc": 9, "Zbkx": 10}
# Instruções com um ciclo a mais no estágio EX
SLOW = frozenset({"clz", "ctz", "cpop", "clmul", "clmulr", "clmulh"})


def unit_vector(instr: Instruction) -> int:
    """Devolve o vetor de unidades da instrução.

    Parameters
    ----------
    instr : Instruction
        Instrução.

    Returns
    -------
    int
        Um bit ligado; o que a Zbb divide com a Zbkb é da unidade Zbkb.
    """
    for name in ("Zbkb", "Zbc", "Zba", "Zbb", "Zbs", "Zbkx"):
        if name in instr.extensions:
            return 1 << UNIT_BITS[name]
    return 0


def drive(dut: Dut, instr: Instruction, values: tuple[int, int, int]) -> int:
    """Aplica a instrução e os operandos nas portas do estágio.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    instr : Instruction
        Instrução.
    values : tuple[int, int, int]
        rs1, rs2 e um valor de enchimento para o campo que a instrução
        não usa.

    Returns
    -------
    int
        O segundo operando que a instrução vê.
    """
    rs1, rs2, noise = values
    immediate = instr.immediate
    dut.i_unit.value = unit_vector(instr)
    dut.i_op.value = instr.op
    dut.i_opcode.value = instr.opcode
    dut.i_rs1.value = rs1
    dut.i_rs2.value = noise if immediate else rs2
    dut.i_imm.value = (rs2 & 31 if immediate else noise & 31) << 20
    return rs2 & 31 if immediate else rs2
