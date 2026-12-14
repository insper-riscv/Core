"""Testes do pulso o_trap_take com Zicsr.

Com Zicsr o núcleo trata a exceção em mtvec, então o_trap fica em
zero. O pulso o_trap_take marca o ciclo em que o núcleo a aceita.

ECALL, EBREAK, uma codificação indefinida e um load desalinhado na
memória de instruções direta (tomado em MEM) levantam o_trap_take por
exatamente um ciclo cada, e as instruções legais entre eles não levantam
nenhum.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import (
    HANDLER_WORD,
    MCAUSE,
    MEPC,
    MRET,
    MTVEC,
    NOP,
    csrrs,
    csrrw,
)
from tests.python.unittests.cores.misaligned_half import lw
from tests.python.unittests.cores.sdram_stall import addi, jal_self, lui, sw
from tests.python.unittests.dut import Dut

ECALL = 0x00000073
EBREAK = 0x00100073
UNDEFINED = 0xFFFFFFFF
IMEM_PAGE = 0x2
MIN_TRAP_CYCLE = 4
TRAPPING = [ECALL, EBREAK, UNDEFINED, lw(24, 16, 2)]


def build() -> list[int]:
    """Monta o programa com as quatro instruções que geram exceção.

    Returns
    -------
    list[int]
        O programa codificado, com o tratador em ``HANDLER_WORD``.
    """
    program = [
        NOP,
        addi(5, 0, HANDLER_WORD * 4),
        csrrw(0, MTVEC, 5),
        lui(16, IMEM_PAGE),
        lui(7, DATA_BASE >> 12),
    ]
    for word in TRAPPING:
        program += [addi(10, 10, 1), word, addi(10, 10, 1), NOP]
    program += [
        sw(10, 7, 0),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    check_true(len(program) < HANDLER_WORD)
    program += [NOP] * (HANDLER_WORD - len(program))
    program += [
        csrrs(6, MCAUSE, 0),
        csrrs(8, MEPC, 0),
        addi(8, 8, 4),
        csrrw(0, MEPC, 8),
        MRET,
    ]
    return program


@cocotb.test()
async def test_trap_take_is_a_one_cycle_pulse(dut: Dut) -> None:
    """Verifica que trap_take é um pulso de um ciclo.

    Quatro exceções dão quatro pulsos, nunca dois seguidos, e o_trap
    fica em zero porque o núcleo tem os CSRs para registrá-las.
    """
    state = {"pulses": 0, "last": 0, "cycle": 0}

    def watch(dut: Dut) -> None:
        """Confere o ciclo atual e conta os pulsos de o_trap_take.

        Parameters
        ----------
        dut
            Entidade sob teste.
        """
        take = int(dut.o_trap_take.value)
        state["cycle"] += 1
        check_equal(int(dut.o_trap.value), 0, "o_trap pulsed with Zicsr")
        check_true(
            not (take and state["last"]), "o_trap_take held for two cycles"
        )
        # A primeira busca responde com uma palavra vazia antes de a
        # memória de programa ser lida.
        if state["cycle"] > MIN_TRAP_CYCLE:
            state["pulses"] += take
        state["last"] = take

    dmem = await run_program(dut, build(), monitor=watch, max_cycles=4000)
    check_equal(
        state["pulses"],
        len(TRAPPING),
        f"{state['pulses']} pulses, expected {len(TRAPPING)}",
    )
    check_equal(
        dmem[DATA_BASE],
        2 * len(TRAPPING),
        "the program did not resume after each trap",
    )
