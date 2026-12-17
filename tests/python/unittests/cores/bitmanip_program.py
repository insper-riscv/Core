"""Programa que executa as instruções de bits no núcleo.

Cada instrução roda com vários pares de operandos, com o destino sujo
antes, e o resultado é gravado logo depois (adiantamento). Uma instrução
de uma extensão desligada causa trap, o tratador a conta e a pula, e o
destino continua sujo. No fim vêm as dependências entre instruções: o
operando vindo de um load, instruções em sequência e um desvio sobre o
resultado.
"""

from tests.python.unittests.checks import check_equal, pseudo_random
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import (
    MEPC,
    MRET,
    MTVEC,
    csrrs,
    csrrw,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    b_type,
    jal_self,
    lw,
    sw,
)
from tests.python.unittests.cores.zicond import load_value
from tests.python.unittests.dut import Dut
from tests.python.utils.bitmanip import INSTRUCTIONS, Instruction

DIRTY = 0x55
# Ponteiro dos resultados, contador de traps e registradores de teste.
BASE, COUNT, SCRATCH, RD, RS1, RS2 = 7, 12, 10, 8, 5, 6
COUNT_SLOT = 500
CHAIN_SLOT = 480
PAIRS = (
    (0x12345678, 0x0000000D),
    (0x80000000, 0xFFFFFFFF),
    (0x0000FF00, 0x76543210),
    (0xFFFFFFFF, 0x80000020),
)
RANDOM_PAIRS = 2


def _operand_pairs() -> list[tuple[int, int]]:
    """Devolve os pares de operandos de cada instrução.

    Returns
    -------
    list[tuple[int, int]]
        Pares fixos e pseudoaleatórios.
    """
    values = pseudo_random(31, 2 * RANDOM_PAIRS, 32)
    extra = [(values[2 * i], values[2 * i + 1]) for i in range(RANDOM_PAIRS)]
    return [*PAIRS, *extra]


def _case(instr: Instruction, rs1: int, rs2: int) -> tuple[list[int], int]:
    """Monta uma execução e calcula o resultado dela.

    Parameters
    ----------
    instr : Instruction
        Instrução.
    rs1 : int
        Valor de rs1.
    rs2 : int
        Valor de rs2, ou o imediato nos 5 bits baixos.

    Returns
    -------
    tuple[list[int], int]
        Código e valor esperado.
    """
    code = load_value(RS1, rs1) + load_value(RS2, rs2)
    code.append(addi(RD, 0, DIRTY))
    field = rs2 & 31 if instr.immediate else RS2
    code.append(instr.encode(RD, RS1, field))
    second = rs2 & 31 if instr.immediate else rs2
    return code, instr.spec(rs1, second)


def _chain(enabled: frozenset[str]) -> tuple[list[int], list[int]]:
    """Monta as dependências entre instruções das extensões ligadas.

    Parameters
    ----------
    enabled : frozenset[str]
        Extensões ligadas.

    Returns
    -------
    tuple[list[int], list[int]]
        Código e palavras esperadas a partir de CHAIN_SLOT.
    """
    ready = [i for i in INSTRUCTIONS if i.extensions & enabled]
    if not ready:
        return [], []
    value, other = 0x1234ABCD, 0x00F0000F
    code = load_value(RS2, other) + load_value(RD, value)
    code.append(sw(RD, BASE, 4 * CHAIN_SLOT))
    words: list[int] = [value]
    # load seguido do uso, e cada resultado usado na instrução seguinte
    code.append(lw(RD, BASE, 4 * CHAIN_SLOT))
    for instr in ready:
        field = other & 31 if instr.immediate else RS2
        code.append(instr.encode(RD, RD, field))
        second = other & 31 if instr.immediate else other
        value = instr.spec(value, second)
    code.append(sw(RD, BASE, 4 * (CHAIN_SLOT + 1)))
    words.append(value)
    # o mesmo registrador nas duas fontes, e um desvio sobre o resultado
    last = ready[-1]
    field = other & 31 if last.immediate else RD
    code.append(last.encode(RD, RD, field))
    value = last.spec(value, other & 31 if last.immediate else value)
    code.append(addi(SCRATCH, 0, 1))
    # BNE de rd com x0 pula a instrução que zera o marcador
    code.append(b_type(0b001, RD, 0, 8))
    code.append(addi(SCRATCH, 0, 0))
    code.append(sw(SCRATCH, BASE, 4 * (CHAIN_SLOT + 2)))
    words.append(int(value != 0))
    return code, words


def _prologue() -> list[int]:
    """Devolve o tratador de trap e a preparação dos registradores.

    Returns
    -------
    list[int]
        Palavras do início do programa.
    """
    # jal x0, +24 salta o tratador, que fica nas cinco palavras abaixo
    return [
        0x0180006F,
        addi(COUNT, COUNT, 1),
        csrrs(SCRATCH, MEPC, 0),
        addi(SCRATCH, SCRATCH, 4),
        csrrw(0, MEPC, SCRATCH),
        MRET,
        addi(13, 0, 4),
        csrrw(0, MTVEC, 13),
        addi(COUNT, 0, 0),
        *load_value(BASE, DATA_BASE),
    ]


def _is_legal(instr: Instruction, enabled: frozenset[str]) -> bool:
    """Diz se o núcleo executa a instrução sem trap.

    Parameters
    ----------
    instr : Instruction
        Instrução.
    enabled : frozenset[str]
        Extensões ligadas no núcleo.

    Returns
    -------
    bool
        Verdadeiro quando uma extensão ligada a tem. O zext.h é o pack
        com rs2 = x0, então com a Zbkb ligada a palavra também é legal.
    """
    if instr.extensions & enabled:
        return True
    return instr.name == "zext.h" and "Zbkb" in enabled


def build(enabled: frozenset[str]) -> tuple[list[int], dict[int, int]]:
    """Monta o programa e o que a memória de dados deve conter.

    Parameters
    ----------
    enabled : frozenset[str]
        Extensões ligadas no núcleo.

    Returns
    -------
    tuple[list[int], dict[int, int]]
        Programa e {palavra: valor esperado}.
    """
    program = _prologue()
    expected: dict[int, int] = {}
    traps = 0
    slot = 0
    for instr in INSTRUCTIONS:
        for rs1, rs2 in _operand_pairs():
            code, want = _case(instr, rs1, rs2)
            legal = _is_legal(instr, enabled)
            program += [*code, sw(RD, BASE, 4 * slot)]
            expected[slot] = want if legal else DIRTY
            traps += 0 if legal else 1
            slot += 1
    chain, words = _chain(enabled)
    program += chain
    expected.update({CHAIN_SLOT + i: w for i, w in enumerate(words)})
    expected[COUNT_SLOT] = traps
    program += [
        sw(COUNT, BASE, 4 * COUNT_SLOT),
        addi(14, 0, 1),
        sw(14, BASE, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    return program, expected


async def run_and_check(dut: Dut, enabled: frozenset[str]) -> None:
    """Executa o programa e confere os resultados e os traps.

    Parameters
    ----------
    dut : Dut
        Núcleo sob teste.
    enabled : frozenset[str]
        Extensões ligadas no núcleo.
    """
    program, expected = build(enabled)
    dmem = await run_program(dut, program, max_cycles=20000)
    per_instruction = len(_operand_pairs())
    for slot, want in expected.items():
        got = dmem.get(DATA_BASE + 4 * slot, 0)
        label = f"slot {slot}"
        if slot < per_instruction * len(INSTRUCTIONS):
            label = INSTRUCTIONS[slot // per_instruction].name
        check_equal(got, want, f"{label}: {got:#x}, expected {want:#x}")
