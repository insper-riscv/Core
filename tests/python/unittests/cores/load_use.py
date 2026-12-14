"""Testes de load-use do núcleo.

Uma instrução logo atrás de um load recebe o dado alinhado e estendido,
e espera dois ciclos de stall por ele.

O dado do load é registrado ao fim do WB e o forwarding o lê desse
registrador. Cada caso é um load de uma largura e deslocamento, a
instrução que o usa no slot seguinte e um store do resultado. Os valores
devem ser a palavra alinhada e estendida mais um, e o evento de stall de
load-use deve contar dois ciclos por caso.
"""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import NOP
from tests.python.unittests.cores.misaligned_half import (
    lh,
    lhu,
    load_constant,
    lw,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    i_type,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.cores.zihpm import (
    HPMCOUNTER3,
    MHPMEVENT3,
    csrrs,
    csrrw,
)
from tests.python.unittests.dut import Dut

WORD = 0x8091A2B3
LOAD_USE_EVENT = 8
STALLS_PER_CASE = 2
DATA, RESULT, DMEM = 10, 11, 7
COUNT_SLOT = 0x7F0
RESULT_BASE = 0x100


def lb(rd: int, rs1: int, imm: int) -> int:
    """Monta lb.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador de base.
    imm : int
        Deslocamento.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return i_type(0x03, rd, 0b000, rs1, imm)


def lbu(rd: int, rs1: int, imm: int) -> int:
    """Monta lbu.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador de base.
    imm : int
        Deslocamento.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return i_type(0x03, rd, 0b100, rs1, imm)


def _sign(value: int, bits: int):
    """Estende o sinal de `value` de `bits` bits para 32 bits."""
    if value >> (bits - 1):
        value -= 1 << bits
    return value & 0xFFFFFFFF


def _field(offset: int, bits: int):
    """Devolve o campo de `bits` bits de WORD no byte `offset`."""
    return (WORD >> (8 * offset)) & ((1 << bits) - 1)


def _cases():
    """Devolve (montador, deslocamento, valor esperado) por caso."""
    cases = [(lb, o, _sign(_field(o, 8), 8)) for o in range(4)]
    cases += [(lbu, o, _field(o, 8)) for o in range(4)]
    cases += [(lh, o, _sign(_field(o, 16), 16)) for o in (0, 2)]
    cases += [(lhu, o, _field(o, 16)) for o in (0, 2)]
    cases.append((lw, 0, WORD))
    return cases


def _program():
    """Devolve o programa: um load, seu usuário e um store por caso."""
    program = [
        NOP,
        lui(DMEM, DATA_BASE >> 12),
        *load_constant(12, WORD),
        sw(12, DMEM, 0x40),
        addi(5, 0, LOAD_USE_EVENT),
        csrrw(0, MHPMEVENT3, 5),
    ]
    for index, (load, offset, _) in enumerate(_cases()):
        program += [
            load(DATA, DMEM, 0x40 + offset),
            addi(RESULT, DATA, 1),
            sw(RESULT, DMEM, RESULT_BASE + 4 * index),
        ]
    program += [
        csrrs(13, HPMCOUNTER3),
        sw(13, DMEM, COUNT_SLOT),
        addi(14, 0, 1),
        sw(14, DMEM, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    return program


@cocotb.test()
async def test_the_dependent_gets_the_extended_data_and_waits(
    dut: Dut,
) -> None:
    """Verifica o dado do load adiantado do WB2 e o custo do stall."""
    dmem = await run_program(dut, _program(), max_cycles=3000)
    cases = _cases()
    for index, (_, offset, value) in enumerate(cases):
        got = dmem[DATA_BASE + RESULT_BASE + 4 * index]
        check_equal(got, (value + 1) & 0xFFFFFFFF, f"case {index} @{offset}")
    check_equal(
        dmem[DATA_BASE + COUNT_SLOT],
        STALLS_PER_CASE * len(cases),
        "load-use stall cycles",
    )
