"""Testes dos gatilhos de depuração (Sdtrig) no núcleo.

O primeiro teste usa a ação de exceção no modo M: o próprio programa
arma os gatilhos e o tratador registra mcause, mepc e mtval de cada
disparo. O segundo usa a ação de depuração: o depurador arma os
gatilhos pelo modo de depuração e o hart para antes da instrução, com
dcsr.cause igual a 2.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import (
    MRET,
    MTVEC,
    NOP,
    csrrs,
    csrrw,
)
from tests.python.unittests.cores.sdext_support import (
    DCSR,
    DPC,
    ECALL,
    Debugger,
    Script,
    cause_of,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    b_type,
    jal_self,
    lui,
    lw,
    sw,
)
from tests.python.unittests.dut import Dut

TSELECT = 0x7A0
TDATA1 = 0x7A1
TDATA2 = 0x7A2
TINFO = 0x7A4
TCONTROL = 0x7A5
MSTATUS = 0x300
MIE = 0x304
MEPC = 0x341
MCAUSE = 0x342
MTVAL = 0x343

ICOUNT = 8
ITRIGGER = 9
ETRIGGER = 10

MCONTROL6 = 6 << 28
ICOUNT_TYPE = 3 << 28
ITRIGGER_TYPE = 4 << 28
ETRIGGER_TYPE = 5 << 28
DMODE = 1 << 27
ACT_DEBUG = 1 << 12
CHAIN = 1 << 11
NAPOT = 1 << 7
GE = 2 << 7
LT = 3 << 7
M = 1 << 6
EXECUTE = 4
STORE = 2
LOAD = 1
ICOUNT_M = 1 << 9
EVENT_DEBUG = 1
MTE = 8

BREAKPOINT = 3
CAUSE_TRIGGER = 2
M_ECALL = 11
MSI_CAUSE = 3

WATCH_STORE = DATA_BASE + 0x100
WATCH_LOAD = DATA_BASE + 0x104
RANGE_LOW = DATA_BASE + 0x200
RANGE_HIGH = DATA_BASE + 0x210
NAPOT_BASE = DATA_BASE + 0x300
NAPOT_BYTES = 16
LOG = DATA_BASE + 0x600
LOG_WORDS = 3
HANDLER_WORD = 4
MAIN_WORD = 32
BRANCH_NOT_EQUAL = 1


def li(rd: int, value: int) -> list[int]:
    """Carrega uma constante de 32 bits em um registrador.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    value : int
        A constante.

    Returns
    -------
    list of int
        lui e addi.
    """
    low = ((value & 0xFFF) ^ 0x800) - 0x800
    high = ((value - low) >> 12) & 0xFFFFF
    return [lui(rd, high), addi(rd, rd, low)]


def write_csr(csr: int, value: int) -> list[int]:
    """Escreve uma constante num CSR, usando x5.

    Parameters
    ----------
    csr : int
        Endereço do CSR.
    value : int
        A constante.

    Returns
    -------
    list of int
        As instruções.
    """
    return [*li(5, value), csrrw(0, csr, 5)]


def trigger(index: int, tdata2: int, tdata1: int) -> list[int]:
    """Arma um gatilho.

    Parameters
    ----------
    index : int
        Índice em tselect.
    tdata2 : int
        Valor de tdata2.
    tdata1 : int
        Valor de tdata1.

    Returns
    -------
    list of int
        As instruções.
    """
    return [
        *write_csr(TSELECT, index),
        *write_csr(TDATA2, tdata2),
        *write_csr(TDATA1, tdata1),
    ]


def handler() -> list[int]:
    """Registra mcause, mepc e mtval e volta à instrução seguinte.

    O load do endereço vigiado confere que o tratador, com
    tcontrol.mte em 0, não dispara o gatilho de load de novo.

    Returns
    -------
    list of int
        As instruções do tratador.
    """
    return [
        csrrs(10, MCAUSE, 0),
        sw(10, 22, 0),
        csrrs(11, MEPC, 0),
        sw(11, 22, 4),
        csrrs(12, MTVAL, 0),
        sw(12, 22, 8),
        lw(13, 7, WATCH_LOAD - DATA_BASE),
        addi(22, 22, 4 * LOG_WORDS),
        addi(11, 11, 4),
        csrrw(0, MEPC, 11),
        MRET,
    ]


def exception_program() -> tuple[list[int], list[tuple[int, int, int]]]:
    """Monta o programa do modo M e os disparos esperados.

    Returns
    -------
    tuple of (list of int, list of tuple)
        As palavras a partir do endereço 0 e, por disparo, mcause, mepc
        e mtval.
    """
    words = [
        NOP,
        lui(7, DATA_BASE >> 12),
        jal_word(MAIN_WORD - 2),
    ]
    words += [NOP] * (HANDLER_WORD - len(words))
    words += handler()
    words += [NOP] * (MAIN_WORD - len(words))
    words += [*li(22, LOG), *write_csr(MTVEC, 4 * HANDLER_WORD)]
    words += write_csr(TCONTROL, MTE)
    words += trigger(1, WATCH_STORE, MCONTROL6 | M | STORE)
    words += trigger(2, WATCH_LOAD, MCONTROL6 | M | LOAD)
    words += trigger(3, RANGE_LOW, MCONTROL6 | M | STORE | GE | CHAIN)
    words += trigger(4, RANGE_HIGH, MCONTROL6 | M | STORE | LT)
    napot = NAPOT_BASE | (NAPOT_BYTES // 2 - 1)
    words += trigger(5, napot, MCONTROL6 | M | STORE | NAPOT)
    expected: list[tuple[int, int, int]] = []

    # Execução: o endereço vigiado é o da instrução depois do armar.
    arm = trigger(0, 0, MCONTROL6 | M | EXECUTE)
    target = 4 * (len(words) + len(arm))
    words += trigger(0, target, MCONTROL6 | M | EXECUTE)
    words.append(addi(20, 20, 1))
    expected.append((BREAKPOINT, target, target))

    def access(word: int, address: int, *, fires: bool) -> None:
        words.append(word)
        if fires:
            expected.append((BREAKPOINT, 4 * (len(words) - 1), address))

    words.append(addi(21, 0, 77))
    access(sw(21, 7, WATCH_STORE - DATA_BASE), WATCH_STORE, fires=True)
    access(sw(21, 7, WATCH_STORE - DATA_BASE + 4), 0, fires=False)
    access(lw(23, 7, WATCH_LOAD - DATA_BASE), WATCH_LOAD, fires=True)
    for offset, fires in ((-4, False), (0, True), (12, True), (16, False)):
        address = RANGE_LOW + offset
        access(sw(21, 7, address - DATA_BASE), address, fires=fires)
    for offset, fires in ((-4, False), (0, True), (12, True), (16, False)):
        address = NAPOT_BASE + offset
        access(sw(21, 7, address - DATA_BASE), address, fires=fires)

    # icount: duas instruções e o disparo antes da terceira.
    words += write_csr(TSELECT, ICOUNT)
    words += write_csr(TDATA1, ICOUNT_TYPE | (2 << 10) | ICOUNT_M)
    words += [addi(24, 24, 1), addi(24, 24, 1)]
    expected.append((BREAKPOINT, 4 * len(words), 0))
    words.append(addi(24, 24, 1))
    words.append(addi(24, 24, 1))

    words += [
        sw(20, 7, 0),
        sw(23, 7, 4),
        sw(24, 7, 8),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    return words, expected


def jal_word(words: int) -> int:
    """Codifica um jal x0 para frente.

    Parameters
    ----------
    words : int
        Distância em palavras.

    Returns
    -------
    int
        A instrução.
    """
    imm = words * 4
    return (
        ((imm >> 20) & 1) << 31
        | ((imm >> 1) & 0x3FF) << 21
        | ((imm >> 11) & 1) << 20
        | ((imm >> 12) & 0xFF) << 12
        | 0x6F
    )


@cocotb.test()
async def test_breakpoint_action(dut: Dut) -> None:
    """Gatilhos de execução, load, store, faixa, NAPOT e icount."""
    words, expected = exception_program()
    memory = await run_program(dut, words, max_cycles=20000, boot_fetch=True)
    logged = [
        tuple(memory.get(LOG + 4 * (LOG_WORDS * i + k)) for k in range(3))
        for i in range(len(expected))
    ]
    check_equal(logged, expected)
    check_equal(memory.get(LOG + 4 * LOG_WORDS * len(expected)), None)
    # A instrução com o gatilho não executa: o registrador e a memória
    # ficam como estavam.
    check_equal(memory.get(DATA_BASE), 0)
    check_equal(memory.get(WATCH_STORE), None)
    check_equal(memory.get(WATCH_STORE + 4), 77)
    check_equal(memory.get(DATA_BASE + 4), 0)
    check_equal(memory.get(DATA_BASE + 8), 3)


LOOP_WORD = 24
WATCHED = DATA_BASE + 0x100
# Posições no laço: addi, sw, csrw tdata1, ecall e bne.
STORE_PC = 4 * (LOOP_WORD + 1)
TRAP_WORD = 64


def debug_program() -> list[int]:
    """Monta o laço que o depurador vigia.

    O laço soma um, grava o contador, tenta desarmar o gatilho 0 e faz
    um ECALL, que o tratador pula. A interrupção de software fica
    habilitada.

    Returns
    -------
    list of int
        As palavras a partir do endereço 0.
    """
    words = [NOP, lui(7, DATA_BASE >> 12)]
    words += write_csr(MTVEC, 4 * TRAP_WORD)
    words += write_csr(MIE, 1 << MSI_CAUSE)
    words += write_csr(MSTATUS, 1 << 3)
    words += write_csr(TSELECT, 0)
    words += [NOP] * (LOOP_WORD - len(words))
    words += [
        addi(5, 5, 1),
        sw(5, 7, WATCHED - DATA_BASE),
        csrrw(0, TDATA1, 0),
        ECALL,
        b_type(BRANCH_NOT_EQUAL, 5, 6, -16),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    words += [NOP] * (TRAP_WORD - len(words))
    words += [
        csrrs(10, MCAUSE, 0),
        b_type(BRANCH_NOT_EQUAL, 10, 9, 16),
        csrrs(11, MEPC, 0),
        addi(11, 11, 4),
        csrrw(0, MEPC, 11),
        MRET,
    ]
    return words


ITERATIONS = 400


@cocotb.test()
async def test_debug_action(dut: Dut) -> None:
    """Ação de depuração em execução, store, icount e traps."""

    def arm(dbg: Debugger, index: int, tdata2: int, tdata1: int) -> Script:
        yield from dbg.write_csr(TSELECT, index)
        yield from dbg.write_csr(TDATA2, tdata2)
        yield from dbg.write_csr(TDATA1, tdata1)

    def stopped(dbg: Debugger) -> Script:
        yield from dbg.resume()
        yield from dbg.until("o_dbg_halted")
        dcsr = yield from dbg.read_csr(DCSR)
        check_equal(cause_of(dcsr), CAUSE_TRIGGER)

    def script(dbg: Debugger) -> Script:
        yield from dbg.halt()
        yield from dbg.write_gpr(6, ITERATIONS)
        yield from dbg.write_gpr(9, M_ECALL)
        yield from dbg.write_csr(TSELECT, ICOUNT)
        info = yield from dbg.read_csr(TINFO)
        check_equal(info, 1 << 24 | 1 << 15 | 1 << 3)
        base = MCONTROL6 | DMODE | ACT_DEBUG | M
        yield from arm(dbg, 0, STORE_PC, base | EXECUTE)
        for _ in range(3):
            yield from stopped(dbg)
            check_equal((yield from dbg.read_csr(DPC)), STORE_PC)
        # O programa escreveu zero em tdata1 a cada volta e o gatilho
        # continuou armado. Agora ele vigia o store no contador.
        yield from arm(dbg, 0, WATCHED, base | STORE)
        yield from stopped(dbg)
        check_equal((yield from dbg.read_csr(DPC)), STORE_PC)
        yield from dbg.write_csr(TDATA1, 0)
        # icount: três instruções e a parada antes da quarta.
        yield from dbg.write_csr(TSELECT, ICOUNT)
        yield from dbg.write_csr(
            TDATA1,
            ICOUNT_TYPE | DMODE | (2 << 10) | ICOUNT_M | EVENT_DEBUG,
        )
        yield from stopped(dbg)
        check_equal((yield from dbg.read_csr(DPC)), STORE_PC + 8)
        yield from dbg.write_csr(TDATA1, 0)
        # etrigger: o ECALL do laço, parando no tratador.
        yield from arm(
            dbg,
            ETRIGGER,
            1 << M_ECALL,
            ETRIGGER_TYPE | DMODE | ICOUNT_M | EVENT_DEBUG,
        )
        yield from stopped(dbg)
        check_equal((yield from dbg.read_csr(DPC)), 4 * TRAP_WORD)
        check_equal((yield from dbg.read_csr(MCAUSE)), M_ECALL)
        yield from dbg.write_csr(TDATA1, 0)
        # itrigger: a interrupção de software, parando no tratador.
        yield from arm(
            dbg,
            ITRIGGER,
            1 << MSI_CAUSE,
            ITRIGGER_TYPE | DMODE | ICOUNT_M | EVENT_DEBUG,
        )
        dbg.dut.i_irq_software.value = 1
        yield from stopped(dbg)
        dbg.dut.i_irq_software.value = 0
        check_equal((yield from dbg.read_csr(DPC)), 4 * TRAP_WORD)
        check_equal((yield from dbg.read_csr(MCAUSE)), 0x80000000 | MSI_CAUSE)
        yield from dbg.write_csr(TDATA1, 0)
        yield from dbg.resume()

    debugger = Debugger(dut, script)
    memory = await run_program(
        dut,
        debug_program(),
        max_cycles=60000,
        boot_fetch=True,
        monitor=debugger,
    )
    check_true(debugger.finished, "the debug script did not finish")
    check_equal(memory.get(WATCHED), ITERATIONS)


def c_increment(rd: int) -> int:
    """Codifica c.addi rd, 1.

    Parameters
    ----------
    rd : int
        Registrador.

    Returns
    -------
    int
        A instrução de 16 bits.
    """
    return 0x0005 | rd << 7


C_NOP = 0x0001
# Os dois bits baixos de uma instrução de 32 bits.
LENGTH_32 = 0b11
# Instruções de 16 bits em 2 mod 4 e em 0 mod 4 e uma de 32 bits partida
# entre duas palavras, cada uma somando um no seu registrador.
SHORT_HIGH = 4 * LOOP_WORD + 2
SHORT_LOW = SHORT_HIGH + 2
SPLIT_WORD_PC = SHORT_LOW + 2
COUNTED = (20, 21, 23, 22)
STOPS = (SHORT_HIGH, SHORT_LOW, SPLIT_WORD_PC)


def halfword_program() -> list[int]:
    """Monta o programa dos pontos de parada em instruções de 16 bits.

    Returns
    -------
    list of int
        As palavras a partir do endereço 0.
    """
    split = addi(23, 23, 1)
    words = [NOP, lui(7, DATA_BASE >> 12)]
    words += [addi(rd, 0, 0) for rd in COUNTED]
    words += [NOP] * (LOOP_WORD - len(words))
    words += [
        C_NOP | c_increment(20) << 16,
        c_increment(21) | (split & 0xFFFF) << 16,
        split >> 16 | c_increment(22) << 16,
    ]
    words += [sw(rd, 7, 4 * i) for i, rd in enumerate(COUNTED)]
    words += [addi(14, 0, 1), sw(14, 7, DONE_ADDR - DATA_BASE), jal_self()]
    return words


@cocotb.test()
async def test_breakpoint_on_a_16_bit_instruction(dut: Dut) -> None:
    """Ponto de parada de hardware em instruções de 16 e de 32 bits."""
    words = halfword_program()

    def parcel(address: int) -> int:
        return words[address // 4] >> (8 * (address % 4)) & 0xFFFF

    # Os dois primeiros alvos são de 16 bits e o terceiro é de 32.
    wide = [parcel(pc) & LENGTH_32 == LENGTH_32 for pc in STOPS]
    check_equal(wide, [False, False, True])

    def script(dbg: Debugger) -> Script:
        yield from dbg.halt()
        for index, address in enumerate(STOPS):
            yield from dbg.write_csr(TSELECT, index)
            yield from dbg.write_csr(TDATA2, address)
            yield from dbg.write_csr(
                TDATA1, MCONTROL6 | DMODE | ACT_DEBUG | M | EXECUTE
            )
        for index, address in enumerate(STOPS):
            yield from dbg.resume()
            yield from dbg.until("o_dbg_halted")
            dcsr = yield from dbg.read_csr(DCSR)
            check_equal(cause_of(dcsr), CAUSE_TRIGGER)
            check_equal((yield from dbg.read_csr(DPC)), address)
            # A instrução parada ainda não executou, as anteriores sim.
            for done, rd in enumerate(COUNTED):
                value = yield from dbg.read_gpr(rd)
                check_equal(value, int(done < index), f"x{rd} em {address}")
            yield from dbg.write_csr(TSELECT, index)
            yield from dbg.write_csr(TDATA1, 0)
        yield from dbg.resume()

    debugger = Debugger(dut, script)
    memory = await run_program(
        dut, words, max_cycles=60000, boot_fetch=True, monitor=debugger
    )
    check_true(debugger.finished, "the debug script did not finish")
    check_equal([memory.get(DATA_BASE + 4 * i) for i in range(4)], [1] * 4)
