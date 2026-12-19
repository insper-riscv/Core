"""Testes do modo de depuração (Sdext) no núcleo.

O programa soma 1 a N num laço e grava a soma parcial a cada volta. Um
depurador de teste para o hart, lê e escreve registradores, CSRs e
memória, anda passo a passo e continua, e o resultado final tem de ser o
de quem nunca foi parado.
"""

from itertools import pairwise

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
    CAUSE_EBREAK,
    CAUSE_HALTREQ,
    CAUSE_RESETHALT,
    CAUSE_STEP,
    DCSR,
    DCSR_EBREAKM,
    DCSR_STEP,
    DDATA0,
    DPC,
    DRET,
    DSCRATCH1,
    EBREAK,
    ECALL,
    Debugger,
    Script,
    bit,
    cause_of,
)
from tests.python.unittests.cores.sdram_stall import (
    add,
    addi,
    b_type,
    jal_self,
    lui,
    lw,
    r_type,
    sw,
)
from tests.python.unittests.dut import Dut
from tests.python.utils.rvfi import TraceRecorder

PARTIAL = 0x100
TOTAL = 0x104
COUNT = 0x108
TRAPS = 0x200
BRANCH_NOT_EQUAL = 1
ITERATIONS = 200
SUM = ITERATIONS * (ITERATIONS + 1) // 2
MEPC = 0x341
MCAUSE = 0x342
MTVAL = 0x343
MSCRATCH = 0x340
MIE = 0x304
MSTATUS = 0x300
MINSTRET = 0xB02
MTIE = 1 << 7
MSTATUS_MIE = 1 << 3
HANDLER_WORD = 128
ILLEGAL_CAUSE = 2
ECALL_CAUSE = 11
# Palavras do laço: índice 5 (addi) a 8 (bne).
LOOP_FIRST = 5
LOOP_LAST = 8
MCYCLE_UNKNOWN = 0x7C0
SDRAM_BASE = 0x40000000
STALL_ITERATIONS = 60
FUNCT7_MULDIV = 1
FUNCT3_DIVU = 5


def _finish() -> list[int]:
    """Devolve o fim do programa: grava o marcador e para no lugar.

    Returns
    -------
    list of int
        Palavras.
    """
    return [addi(14, 0, 1), sw(14, 7, DONE_ADDR - DATA_BASE), jal_self()]


def loop_program() -> list[int]:
    """Monta o programa da soma.

    Returns
    -------
    list of int
        Palavras a partir do endereço 0.
    """
    return [
        NOP,
        lui(7, DATA_BASE >> 12),
        addi(5, 0, 0),
        addi(6, 0, 0),
        addi(9, 0, ITERATIONS),
        addi(6, 6, 1),
        add(5, 5, 6),
        sw(5, 7, PARTIAL),
        b_type(BRANCH_NOT_EQUAL, 6, 9, -12),
        sw(5, 7, TOTAL),
        *_finish(),
    ]


def trap_program(body: list[int]) -> list[int]:
    """Monta um programa com um tratador que registra e pula a causa.

    O tratador grava mcause na posição seguinte de TRAPS, conta em x12 e
    volta para a instrução depois da que falhou.

    Parameters
    ----------
    body : list of int
        Instruções entre o prólogo e o fim.

    Returns
    -------
    list of int
        Palavras.
    """
    program = [
        NOP,
        lui(7, DATA_BASE >> 12),
        addi(12, 0, 0),
        addi(13, 0, HANDLER_WORD * 4),
        csrrw(0, MTVEC, 13),
        *body,
        sw(12, 7, COUNT),
        *_finish(),
    ]
    program += [NOP] * (HANDLER_WORD - len(program))
    return [
        *program,
        csrrs(10, MCAUSE, 0),
        sw(10, 7, TRAPS),
        addi(12, 12, 1),
        csrrs(10, MEPC, 0),
        addi(10, 10, 4),
        csrrw(0, MEPC, 10),
        MRET,
    ]


def _next_pc(pc: int, x6: int, x9: int) -> int:
    """Devolve o PC seguinte do programa da soma.

    Parameters
    ----------
    pc : int
        PC da instrução executada.
    x6, x9 : int
        Contador e limite antes dela.

    Returns
    -------
    int
        O próximo PC.
    """
    if pc == 4 * LOOP_LAST and x6 != x9:
        return 4 * LOOP_FIRST
    return pc + 4


async def _run(
    dut: Dut, program: list[int], debugger: Debugger
) -> dict[int, int]:
    """Roda o programa com o depurador e confere que o roteiro acabou.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    program : list of int
        Programa.
    debugger : Debugger
        Depurador.

    Returns
    -------
    dict of {int: int}
        A memória de dados.
    """
    memory = await run_program(
        dut, program, max_cycles=40000, boot_fetch=True, monitor=debugger
    )
    check_true(debugger.finished, "the debug script did not finish")
    return memory


def _halt_step_continue(dbg: Debugger) -> Script:
    """Para, inspeciona, anda passo a passo e continua."""
    dut = dbg.dut
    yield from dbg.wait(60)
    yield from dbg.halt()
    check_equal(bit(dut, "o_dbg_running"), 0)
    stopped_at = dbg.retired
    yield from dbg.wait(30)
    check_equal(dbg.retired, stopped_at, "an instruction retired while halted")
    dcsr = yield from dbg.read_csr(DCSR)
    check_equal(dcsr >> 28, 4, "debugver")
    check_equal(cause_of(dcsr), CAUSE_HALTREQ)
    check_equal(dcsr & 3, 3, "prv")
    pc = yield from dbg.read_csr(DPC)
    check_true(4 * LOOP_FIRST <= pc <= 4 * LOOP_LAST, hex(pc))
    yield from dbg.write_csr(DCSR, DCSR_STEP)
    x9 = yield from dbg.read_gpr(9)
    for _ in range(14):
        x6 = yield from dbg.read_gpr(6)
        x5 = yield from dbg.read_gpr(5)
        before = dbg.retired
        after = yield from dbg.step()
        check_equal(dbg.retired, before + 1, f"step at {pc:#x}")
        check_equal(cause_of((yield from dbg.read_csr(DCSR))), CAUSE_STEP)
        # O x6 que o desvio compara é o de antes dele, que ele não muda.
        check_equal(after, _next_pc(pc, x6, x9), f"next pc of {pc:#x}")
        if pc == 4 * LOOP_FIRST:
            check_equal((yield from dbg.read_gpr(6)), x6 + 1)
        if pc == 4 * (LOOP_FIRST + 1):
            check_equal((yield from dbg.read_gpr(5)), x5 + x6)
        pc = after
    x6 = yield from dbg.read_gpr(6)
    yield from dbg.write_gpr(9, x6 + 3)
    check_equal((yield from dbg.read_gpr(9)), x6 + 3)
    yield from dbg.write_csr(DCSR, 0)
    yield from dbg.resume()
    check_equal(bit(dut, "o_dbg_halted"), 0)


@cocotb.test()
async def test_halt_step_and_continue(dut: Dut) -> None:
    """Parar, andar um passo e continuar, com o estado preservado."""
    limit: list[int] = []

    def script(dbg: Debugger) -> Script:
        yield from _halt_step_continue(dbg)
        yield from dbg.halt()
        limit.append((yield from dbg.read_gpr(9)))
        yield from dbg.resume()

    memory = await _run(dut, loop_program(), Debugger(dut, script))
    wanted = limit[0] * (limit[0] + 1) // 2
    check_equal(memory.get(DATA_BASE + TOTAL), wanted)


@cocotb.test()
async def test_halts_at_any_cycle_do_not_change_the_result(dut: Dut) -> None:
    """Parar e continuar em ciclos variados não muda a soma."""

    def script(dbg: Debugger) -> Script:
        for gap in range(1, 40):
            yield from dbg.wait(gap % 11)
            yield from dbg.halt()
            yield from dbg.resume()

    # Com rvfi_trace, o registro não traz nada do modo de depuração:
    # cada instrução continua onde a anterior disse.
    recorder = TraceRecorder(dut)
    memory = await _run(dut, loop_program(), Debugger(dut, script))
    records = recorder.stop()
    check_equal(memory.get(DATA_BASE + TOTAL), SUM)
    for before, after in pairwise(records):
        check_equal(after["pc_rdata"], before["pc_wdata"], "trace chain")
        check_equal((after["trap"], after["intr"]), (0, 0), "trace flags")


def stall_program() -> list[int]:
    """Monta um laço com multiplicação, divisão e acessos ao barramento.

    Returns
    -------
    list of int
        Palavras a partir do endereço 0.
    """
    return [
        NOP,
        lui(7, DATA_BASE >> 12),
        lui(8, SDRAM_BASE >> 12),
        addi(5, 0, 0),
        addi(6, 0, 0),
        addi(9, 0, STALL_ITERATIONS),
        addi(3, 0, 3),
        # laço: x5 += (i * 3) / 3, passando pelo barramento.
        addi(6, 6, 1),
        r_type(10, 0, 6, 3, FUNCT7_MULDIV),
        r_type(11, FUNCT3_DIVU, 10, 3, FUNCT7_MULDIV),
        sw(11, 8, 0),
        lw(12, 8, 0),
        add(5, 5, 12),
        b_type(BRANCH_NOT_EQUAL, 6, 9, -24),
        sw(5, 7, TOTAL),
        *_finish(),
    ]


@cocotb.test()
async def test_halt_and_step_through_stalls(dut: Dut) -> None:
    """Parada e passo durante multiplicação, divisão e espera."""

    def script(dbg: Debugger) -> Script:
        for gap in range(1, 30):
            yield from dbg.wait(gap % 13)
            yield from dbg.halt()
            yield from dbg.resume()
        yield from dbg.halt()
        yield from dbg.write_csr(DCSR, DCSR_STEP)
        for _ in range(20):
            before = dbg.retired
            yield from dbg.step()
            check_equal(dbg.retired, before + 1, "one instruction per step")
        yield from dbg.write_csr(DCSR, 0)
        yield from dbg.resume()

    memory = await run_program(
        dut,
        stall_program(),
        max_cycles=60000,
        boot_fetch=True,
        monitor=(debugger := Debugger(dut, script)),
        sdram={},
        sdram_stall=lambda n: n % 7,
    )
    check_true(debugger.finished, "the debug script did not finish")
    wanted = STALL_ITERATIONS * (STALL_ITERATIONS + 1) // 2
    check_equal(memory.get(DATA_BASE + TOTAL), wanted)


@cocotb.test()
async def test_memory_and_scratch_access(dut: Dut) -> None:
    """Loads e stores entregues pelo depurador e os dois dscratch."""

    def script(dbg: Debugger) -> Script:
        yield from dbg.wait(40)
        yield from dbg.halt()
        saved: list[int] = []
        for reg in (10, 11, 12):
            value = yield from dbg.read_gpr(reg)
            saved.append(value)
        yield from dbg.write_gpr(10, DATA_BASE + 0x300)
        yield from dbg.write_gpr(11, 0xCAFE1234)
        yield from dbg.ok(sw(11, 10, 0))
        yield from dbg.ok(lw(12, 10, 0))
        # A instrução seguinte depende do load.
        yield from dbg.ok(add(12, 12, 12))
        check_equal((yield from dbg.read_gpr(12)), 0x95FC2468)
        yield from dbg.write_csr(DSCRATCH1, 0x5A5A0001)
        check_equal((yield from dbg.read_csr(DSCRATCH1)), 0x5A5A0001)
        for reg, value in zip((10, 11, 12), saved, strict=True):
            yield from dbg.write_gpr(reg, value)
        yield from dbg.resume()

    memory = await _run(dut, loop_program(), Debugger(dut, script))
    check_equal(memory.get(DATA_BASE + 0x300), 0xCAFE1234)
    check_equal(memory.get(DATA_BASE + TOTAL), SUM)


@cocotb.test()
async def test_errors_in_debug_mode_do_not_trap(dut: Dut) -> None:
    """Uma exceção no modo de depuração só sinaliza erro."""
    bad = [
        csrrs(SCRATCH, MCYCLE_UNKNOWN, 0),
        ECALL,
        MRET,
        b_type(0, 0, 0, 8),
        0x0000006F,
        0x00000067,
        0x00000017,
        0x00000001,
        0x00000000,
        # Load desalinhado na BOOT_MEMORY: exceção do estágio MEM.
        lw(0, 0, 2),
    ]

    def script(dbg: Debugger) -> Script:
        yield from dbg.wait(40)
        yield from dbg.halt()
        yield from dbg.write_csr(MEPC, 0x40)
        yield from dbg.write_csr(MCAUSE, 7)
        yield from dbg.write_csr(MTVAL, 0x99)
        pc = yield from dbg.read_csr(DPC)
        for instr in bad:
            error, _ = yield from dbg.execute(instr)
            check_true(error, f"{instr:08x} did not fail")
            check_equal(bit(dbg.dut, "o_dbg_halted"), 1)
        error, _ = yield from dbg.execute(EBREAK)
        check_true(not error, "ebreak ends the sequence")
        check_equal((yield from dbg.read_csr(MEPC)), 0x40)
        check_equal((yield from dbg.read_csr(MCAUSE)), 7)
        check_equal((yield from dbg.read_csr(MTVAL)), 0x99)
        check_equal((yield from dbg.read_csr(DPC)), pc)
        yield from dbg.resume()

    memory = await _run(dut, loop_program(), Debugger(dut, script))
    check_equal(memory.get(DATA_BASE + TOTAL), SUM)


SCRATCH = 15


@cocotb.test()
async def test_halt_out_of_reset(dut: Dut) -> None:
    """Com resethaltreq o hart para antes da primeira instrução."""

    def script(dbg: Debugger) -> Script:
        dut.i_dbg_resethaltreq.value = 1
        yield from dbg.until("o_dbg_halted")
        check_equal(dbg.retired, 0)
        check_equal(bit(dut, "o_dbg_havereset"), 1)
        dut.i_dbg_ackhavereset.value = 1
        yield
        yield
        check_equal(bit(dut, "o_dbg_havereset"), 0)
        dut.i_dbg_ackhavereset.value = 0
        check_equal(cause_of((yield from dbg.read_csr(DCSR))), CAUSE_RESETHALT)
        check_equal((yield from dbg.read_csr(DPC)), 0)
        dut.i_dbg_resethaltreq.value = 0
        yield from dbg.resume()

    debugger = Debugger(dut, script)
    dut.i_dbg_resethaltreq.value = 1
    memory = await _run(dut, loop_program(), debugger)
    check_equal(memory.get(DATA_BASE + TOTAL), SUM)


@cocotb.test()
async def test_ebreak_enters_debug_mode(dut: Dut) -> None:
    """Com ebreakm o EBREAK para o hart, sem trap."""
    program = trap_program(
        [addi(11, 0, 1), EBREAK, addi(11, 11, 1), sw(11, 7, 0)]
    )
    where = program.index(EBREAK) * 4

    def script(dbg: Debugger) -> Script:
        yield from dbg.halt()
        yield from dbg.write_csr(DCSR, DCSR_EBREAKM)
        yield from dbg.resume()
        yield from dbg.until("o_dbg_halted")
        check_equal(cause_of((yield from dbg.read_csr(DCSR))), CAUSE_EBREAK)
        check_equal((yield from dbg.read_csr(DPC)), where)
        check_equal((yield from dbg.read_csr(MCAUSE)), 0)
        yield from dbg.write_csr(DPC, where + 4)
        yield from dbg.ok(DRET)
        yield
        check_equal(bit(dbg.dut, "o_dbg_halted"), 0, "dret did not resume")

    memory = await _run(dut, program, Debugger(dut, script))
    check_equal(memory.get(DATA_BASE), 2)
    check_equal(memory.get(DATA_BASE + COUNT), 0, "a trap was taken")


@cocotb.test()
async def test_step_over_a_trap_stops_in_the_handler(dut: Dut) -> None:
    """Um passo sobre um ECALL para no começo do tratador."""
    program = trap_program([NOP, NOP, ECALL, addi(11, 0, 9), sw(11, 7, 0)])
    where = program.index(ECALL) * 4

    def script(dbg: Debugger) -> Script:
        dbg.dut.i_dbg_resethaltreq.value = 0
        yield from dbg.halt()
        yield from dbg.write_csr(DCSR, DCSR_STEP)
        pc = yield from dbg.read_csr(DPC)
        while pc != where:
            pc = yield from dbg.step()
        pc = yield from dbg.step()
        check_equal(pc, HANDLER_WORD * 4)
        check_equal((yield from dbg.read_csr(MCAUSE)), ECALL_CAUSE)
        check_equal((yield from dbg.read_csr(MEPC)), where)
        yield from dbg.write_csr(DCSR, 0)
        yield from dbg.resume()

    memory = await _run(dut, program, Debugger(dut, script))
    check_equal(memory.get(DATA_BASE), 9)
    check_equal(memory.get(DATA_BASE + COUNT), 1)


@cocotb.test()
async def test_debug_csrs_are_illegal_outside_debug_mode(dut: Dut) -> None:
    """Fora do modo de depuração os CSRs dele e o DRET são ilegais."""
    accesses = [
        csrrs(10, DCSR, 0),
        csrrw(0, DPC, 0),
        csrrs(10, DSCRATCH1 - 1, 0),
        csrrw(0, DSCRATCH1, 0),
        csrrs(10, DDATA0, 0),
        DRET,
    ]
    program = trap_program(accesses)

    def script(dbg: Debugger) -> Script:
        yield from dbg.wait(1)

    memory = await _run(dut, program, Debugger(dut, script))
    check_equal(memory.get(DATA_BASE + COUNT), len(accesses))
    check_equal(memory.get(DATA_BASE + TRAPS), ILLEGAL_CAUSE)


@cocotb.test()
async def test_interrupts_wait_for_the_end_of_debugging(dut: Dut) -> None:
    """Parado ou em passo a passo, a interrupção do timer espera."""
    body = [
        addi(10, 0, MTIE),
        csrrw(0, MIE, 10),
        csrrs(0, MSTATUS, 0),
        addi(10, 0, MSTATUS_MIE),
        csrrs(0, MSTATUS, 10),
        # Espera o tratador mexer em x12.
        b_type(0, 12, 0, 0),
    ]
    program = trap_program(body)
    spin = program.index(b_type(0, 12, 0, 0)) * 4
    # O tratador da interrupção desliga o mie e não avança o mepc.
    program[HANDLER_WORD:] = [
        csrrw(0, MIE, 0),
        addi(12, 12, 1),
        MRET,
    ]

    def script(dbg: Debugger) -> Script:
        yield from dbg.wait(60)
        yield from dbg.halt()
        check_equal((yield from dbg.read_csr(DPC)), spin)
        dbg.dut.i_irq_timer.value = 1
        yield from dbg.wait(20)
        yield from dbg.write_csr(DCSR, DCSR_STEP)
        for _ in range(3):
            check_equal((yield from dbg.step()), spin)
        yield from dbg.write_csr(DCSR, 0)
        # O timer segue alto: o tratador desliga o mie.
        yield from dbg.resume()

    dut.i_irq_timer.value = 0
    dut.i_irq_software.value = 0
    dut.i_irq_external.value = 0
    memory = await _run(dut, program, Debugger(dut, script))
    check_equal(memory.get(DATA_BASE + COUNT), 1)
