"""Testes de um load em WB enquanto a unidade M para o pipeline.

Um load em WB mantém seu dado enquanto a unidade de multiplicação e
divisão para o pipeline.

Enquanto a unidade M calcula, o MEM/WB segura a instrução que tem. Um
load em WB deve escrever a palavra que leu, em todo ciclo parado, mesmo
que o load atrás dele em MEM mantenha o habilitador de leitura ligado e
a memória síncrona responda para aquele endereço. O programa põe dois
loads independentes antes de uma instrução M, uma vez na memória de
dados interna e outra na segunda porta da memória de instruções, e os
resultados de M também são conferidos.

Um load que cruza uma palavra leva dois passos em MEM e junta as duas
palavras em WB. Quando uma instrução M em EX para o pipeline durante o
segundo passo, a palavra lida pelo primeiro passo ainda deve estar lá
quando o load chega a WB, de modo que o dado juntado seja o das duas
palavras e não a segunda palavra duas vezes.
"""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.misaligned_half import load_constant
from tests.python.unittests.cores.sdram_stall import (
    addi,
    jal_self,
    lui,
    lw,
    r_type,
    sw,
)
from tests.python.unittests.dut import Dut

IMEM_DATA = 0x200


def mul(rd: int, rs1: int, rs2: int) -> int:
    """Codifica a instrução mul.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Primeiro registrador fonte.
    rs2 : int
        Segundo registrador fonte.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return r_type(rd, 0, rs1, rs2, 1)


def divu(rd: int, rs1: int, rs2: int) -> int:
    """Codifica a instrução divu.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Primeiro registrador fonte.
    rs2 : int
        Segundo registrador fonte.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return r_type(rd, 5, rs1, rs2, 1)


def remu(rd: int, rs1: int, rs2: int) -> int:
    """Codifica a instrução remu.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Primeiro registrador fonte.
    rs2 : int
        Segundo registrador fonte.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return r_type(rd, 7, rs1, rs2, 1)


NOP = addi(0, 0, 0)

PROGRAM = [
    NOP,
    lui(7, DATA_BASE >> 12),  # x7 = base da memória de dados interna
    addi(2, 0, 0x11),
    addi(3, 0, 0x22),
    sw(2, 7, 0),  # dmem[0x8000] = 0x11
    sw(3, 7, 4),  # dmem[0x8004] = 0x22
    NOP,
    NOP,
    NOP,
    lw(4, 7, 0),  # x4 = 0x11, em WB enquanto o mul para
    lw(5, 7, 4),  # x5 = 0x22, em MEM quando o mul começa
    mul(6, 2, 3),  # independente de x4 e x5
    NOP,
    NOP,
    NOP,
    sw(4, 7, 16),
    sw(5, 7, 20),
    sw(6, 7, 24),  # 0x11 * 0x22
    addi(9, 0, IMEM_DATA),
    lw(10, 9, 0),  # porta 2 de instruções, em WB enquanto o divu para
    lw(11, 9, 4),
    divu(12, 3, 2),  # 0x22 / 0x11
    remu(13, 3, 2),  # colado ao divu: 0x22 % 0x11
    NOP,
    NOP,
    NOP,
    sw(10, 7, 28),
    sw(11, 7, 32),
    sw(12, 7, 36),
    sw(13, 7, 40),
    addi(14, 0, 1),
    sw(14, 7, DONE_ADDR - DATA_BASE),  # o programa terminou
    jal_self(),
]

IMEM = {IMEM_DATA: 0xA5A5, IMEM_DATA + 4: 0x5A5A}

EXPECTED_DMEM = {
    0x8010: 0x11,
    0x8014: 0x22,
    0x8018: 0x242,
    0x801C: 0xA5A5,
    0x8020: 0x5A5A,
    0x8024: 0x2,
    0x8028: 0x0,
}


@cocotb.test()
async def test_load_in_wb_during_m_stall(dut: Dut) -> None:
    """Verifica o load em WB durante a parada da unidade M.

    Os registradores guardam as palavras lidas e os resultados de M
    depois das paradas.
    """
    dmem = await run_program(dut, PROGRAM, imem_data=IMEM, max_cycles=1500)
    for addr, want in EXPECTED_DMEM.items():
        check_equal(
            dmem.get(addr),
            want,
            f"dmem[0x{addr:08X}] = {dmem.get(addr, 0):#x}, expected {want:#x}",
        )


CROSSING_WORDS = (0x44F6A577, 0x00112233, 0x8899AABB)
CROSSING_OFFSETS = (1, 2, 3)
CROSSING_SLOT = 0x100
CROSSING_BUFFER = 0x400


def _crossing_program() -> tuple[list[int], dict[int, int]]:
    """Monta um load que cruza a palavra por deslocamento e um mul.

    O mul para o pipeline durante o segundo passo do load.

    Returns
    -------
    tuple[list[int], dict[int, int]]
        O programa e o valor que cada posição de resultado deve ter.
    """
    program = [NOP, lui(7, DATA_BASE >> 12), addi(8, 7, CROSSING_BUFFER)]
    for index, word in enumerate(CROSSING_WORDS):
        program += [*load_constant(6, word), sw(6, 8, 4 * index)]
    program += [addi(2, 0, 3), NOP, NOP, NOP]
    memory = b"".join(word.to_bytes(4, "little") for word in CROSSING_WORDS)
    expected: dict[int, int] = {}
    for number, offset in enumerate(CROSSING_OFFSETS):
        result = 10 + number
        program += [
            lw(result, 8, offset),
            mul(12 + number, 2, 2),
            NOP,
            NOP,
            NOP,
            sw(result, 7, CROSSING_SLOT + 4 * number),
        ]
        end = offset + 4
        expected[DATA_BASE + CROSSING_SLOT + 4 * number] = int.from_bytes(
            memory[offset:end], "little"
        )
    program += [
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    return program, expected


@cocotb.test()
async def test_crossing_load_in_wb_during_m_stall(
    dut: Dut,
) -> None:
    """Verifica o load que cruza a palavra em WB durante a parada de M.

    O mul começa enquanto o load está no segundo passo de MEM, então o
    pipeline fica parado com a memória respondendo a segunda palavra.
    """
    program, expected = _crossing_program()
    dmem = await run_program(dut, program, max_cycles=1500)
    for addr, want in expected.items():
        check_equal(
            dmem.get(addr),
            want,
            f"dmem[0x{addr:08X}] = {dmem.get(addr, 0):#x}, expected {want:#x}",
        )
