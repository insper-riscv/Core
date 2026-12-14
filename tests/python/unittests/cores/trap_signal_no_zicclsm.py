"""Testes do sinal de trap sem Zicsr e sem Zicclsm.

Sem Zicsr e sem Zicclsm, o núcleo não tem CSRs e não executa um acesso
desalinhado.

Todo load e store desalinhado à memória principal levanta o_trap por um
ciclo com a causa do acesso (4 para load, 6 para store) e o PC da
instrução, como o ECALL faz com a causa 11. A instrução não tem efeito:
nenhum registrador é escrito e nada chega à memória. Um acesso alinhado
no mesmo programa continua funcionando.
"""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import NOP
from tests.python.unittests.cores.misaligned_half import lw
from tests.python.unittests.cores.sdram_stall import addi, jal_self, lui, sw
from tests.python.unittests.dut import Dut

MIN_TRAP_CYCLE = 4

ECALL = 0x00000073
SENTINEL = 0x55
LOAD, STORE = 0x03, 0x23


def lh(rd: int, rs1: int, imm: int) -> int:
    """Monte a instrução lh.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador de base.
    imm : int
        Deslocamento de 12 bits.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (
        ((imm & 0xFFF) << 20) | (rs1 << 15) | (0b001 << 12) | (rd << 7) | LOAD
    )


def sh(rs2: int, rs1: int, imm: int) -> int:
    """Monte a instrução sh.

    Parameters
    ----------
    rs2 : int
        Registrador com o dado.
    rs1 : int
        Registrador de base.
    imm : int
        Deslocamento de 12 bits.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (
        ((imm >> 5 & 0x7F) << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (0b001 << 12)
        | ((imm & 0x1F) << 7)
        | STORE
    )


def build() -> list[int]:
    """Monte o programa de teste.

    Returns
    -------
    list[int]
        Palavras do programa.
    """
    return [
        NOP,
        addi(24, 0, SENTINEL),
        lui(7, DATA_BASE >> 12),
        lw(24, 7, 2),
        sw(24, 7, 2),
        lh(24, 7, 1),
        sh(24, 7, 1),
        ECALL,
        sw(24, 7, 8),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]


EXPECTED = [(3 * 4, 4), (4 * 4, 6), (5 * 4, 4), (6 * 4, 6), (7 * 4, 11)]


@cocotb.test()
async def test_misaligned_access_in_data_memory_traps_without_effect(
    dut: Dut,
) -> None:
    """Verifica que acesso desalinhado nos dados gera trap sem efeito.

    Cada acesso desalinhado e o ECALL levantam o_trap uma vez com a
    causa certa e não mudam nada.
    """
    seen: list[tuple[int, int]] = []
    cycles = [0]

    def watch(dut: Dut) -> None:
        """Observe o_trap e registre o PC e a causa de cada trap.

        Parameters
        ----------
        dut : Dut
            Dispositivo sob teste.
        """
        trap = int(dut.o_trap.value)
        cycles[0] += 1
        if trap and cycles[0] > MIN_TRAP_CYCLE:
            seen.append(
                (int(dut.o_trap_pc.value), int(dut.o_trap_cause.value))
            )

    dmem = await run_program(dut, build(), monitor=watch, max_cycles=2000)
    check_equal(seen, EXPECTED, f"signalled {seen}, expected {EXPECTED}")
    check_equal(
        dmem[DATA_BASE + 8],
        SENTINEL,
        "a trapped load wrote its destination, or the aligned store did not "
        "run",
    )
    check_equal(
        dmem.get(DATA_BASE, 0), 0, "a trapped store reached the memory"
    )
