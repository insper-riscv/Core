"""Testes do trace junto do par da Zilsd, da depuração e dos gatilhos.

O par confere o registro RVFI de 8 bytes e os dois acessos da RHTI. A
depuração confere trcstate e que nada do que roda no modo de depuração
sai no RVFI nem na RHTI. Os gatilhos conferem as duas ações que a Sdtrig
tem: a exceção de breakpoint sai como exceção, e a entrada no modo de
depuração sai como trcstate.
"""

from itertools import pairwise
from typing import Any

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import DATA_BASE, run_program
from tests.python.unittests.cores.sdext import loop_program
from tests.python.unittests.cores.sdext_support import (
    DCSR,
    DCSR_STEP,
    DPC,
    Debugger,
    Script,
    bit,
    cause_of,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    i_type,
    jal_self,
    lui,
    s_type,
    sw,
)
from tests.python.unittests.cores.sdtrig import (
    ACT_DEBUG,
    BREAKPOINT,
    CAUSE_TRIGGER,
    DMODE,
    EXECUTE,
    MCONTROL6,
    TDATA1,
    TDATA2,
    TSELECT,
    M,
    exception_program,
)
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import (
    EXCEPTION,
    INTERRUPT,
    RhtiMonitor,
    read,
    watch,
)
from tests.python.utils.rvfi import DRAIN_CYCLES, TraceRecorder

TRCSTATE_ON, TRCSTATE_DEBUG = 0, 1
# dtype do load e do store de uma instrução de vários acessos.
MULTI_LOAD, MULTI_STORE = 2, 3
LOAD, FUNCT3_DOUBLE = 0x03, 3
DONE = DATA_BASE + 0x7FC
LOW, HIGH = 0x11, 0x22
PAIR = (HIGH << 32) | LOW
FULL_MASK = 0xFF
# Endereço, no laço da soma, da instrução que o gatilho vigia.
WATCHED_PC = 24
# Ciclos para o que já estava no pipeline chegar a WB depois da parada.
SETTLE = 10


def pair_program() -> list[int]:
    """Monta os ld e sd em par, com os casos de registrador.

    Returns
    -------
    list of int
        Palavras a partir do endereço 0.
    """
    return [
        lui(7, DATA_BASE >> 12),
        addi(10, 0, LOW),
        addi(11, 0, HIGH),
        s_type(FUNCT3_DOUBLE, 7, 10, 0),
        i_type(LOAD, 12, FUNCT3_DOUBLE, 7, 0),
        addi(16, 7, 0),
        # a base é o par do destino: a palavra alta vem antes
        i_type(LOAD, 16, FUNCT3_DOUBLE, 16, 0),
        i_type(LOAD, 0, FUNCT3_DOUBLE, 7, 0),
        s_type(FUNCT3_DOUBLE, 7, 0, 8),
        addi(14, 0, 1),
        sw(14, 7, DONE - DATA_BASE),
        jal_self(),
    ]


def _check_pair_records(memory: dict[int, dict[str, int]]) -> None:
    """Confere os registros RVFI dos pares, indexados pelo pc."""
    fields = ("mem_addr", "mem_rmask", "mem_wmask", "rd_addr", "rd_wdata")
    loads = {
        16: (DATA_BASE, 12, PAIR),
        24: (DATA_BASE, 16, PAIR),
        28: (DATA_BASE, 0, 0),
    }
    for pc, (address, rd, value) in loads.items():
        record = memory[pc]
        check_equal(
            tuple(record[name] for name in fields),
            (address, FULL_MASK, 0, rd, value),
            f"ld em {pc:#x}",
        )
        check_equal(record["mem_rdata"], PAIR, f"dado do ld em {pc:#x}")
    stores = {12: (DATA_BASE, 10, PAIR), 32: (DATA_BASE + 8, 0, 0)}
    for pc, (address, rs2, value) in stores.items():
        record = memory[pc]
        check_equal(
            tuple(record[name] for name in fields),
            (address, 0, FULL_MASK, 0, 0),
            f"sd em {pc:#x}",
        )
        check_equal(
            (record["rs2_addr"], record["rs2_rdata"], record["mem_wdata"]),
            (rs2, value, value),
            f"fonte do sd em {pc:#x}",
        )


@cocotb.test()
async def test_register_pairs(dut: Dut) -> None:
    """Um registro RVFI de 8 bytes por par, e dois acessos na RHTI."""
    accesses: list[tuple[int, ...]] = []

    def sample() -> None:
        data: Any = dut.o_rhti_data
        if str(data.dretire.value) == "1":
            fields = read(data, "dtype", "daddr", "dsize", "data")
            accesses.append((*fields, *read(dut.o_rhti, "iretire")))

    recorder = TraceRecorder(dut)
    monitor = RhtiMonitor(dut)
    watcher = watch(dut, sample)
    await run_program(dut, pair_program(), boot_fetch=True, drain=DRAIN_CYCLES)
    watcher.cancel()
    monitor.stop()
    memory = {record["pc_rdata"]: record for record in recorder.stop()}

    _check_pair_records(memory)

    base, word = DATA_BASE, 2
    # Cada par é um acesso múltiplo de duas palavras, nunca um de 8
    # bytes: o primeiro sai antes da retirada e o segundo com ela.
    pairs = [
        (MULTI_STORE, base, (LOW, HIGH)),
        (MULTI_LOAD, base, (LOW, HIGH)),
        (MULTI_LOAD, base + 4, (HIGH, LOW)),
        (MULTI_LOAD, base, (LOW, HIGH)),
        (MULTI_STORE, base + 8, (0, 0)),
    ]
    wanted: list[tuple[int, ...]] = []
    for dtype, first, values in pairs:
        second = first - 4 if values[0] == HIGH else first + 4
        wanted.append((dtype, first, word, values[0], 0))
        wanted.append((dtype, second, word, values[1], 1))
    check_equal(accesses[: len(wanted)], wanted, "acessos da RHTI")


class Observer:
    """Acompanha trcstate e o que sai na RHTI a cada ciclo."""

    def __init__(self, dut: Dut) -> None:
        self.debug_cycles = 0
        # itype dos eventos de trap, com a causa.
        self.traps: list[tuple[int, int]] = []
        self.dut = dut
        self.task = watch(dut, self._sample)

    def _sample(self) -> None:
        """Confere um ciclo."""
        rhti: Any = self.dut.o_rhti
        state, iretire, itype, cause = read(
            rhti, "trcstate", "iretire", "itype", "cause"
        )
        if itype in (EXCEPTION, INTERRUPT):
            self.traps.append((itype, cause))
        if state == TRCSTATE_ON:
            return
        check_equal(state, TRCSTATE_DEBUG, "trcstate")
        self.debug_cycles += 1
        data: Any = self.dut.o_rhti_data
        trace: Any = self.dut.o_trace
        check_equal(
            (iretire, itype, int(data.dretire.value), int(trace.valid.value)),
            (0, 0, 0, 0),
            "nada do modo de depuração",
        )

    def state(self) -> int:
        """Devolve o trcstate deste ciclo.

        Returns
        -------
        int
            O valor de o_rhti.trcstate.
        """
        rhti: Any = self.dut.o_rhti
        return int(rhti.trcstate.value)


@cocotb.test()
async def test_debug_mode_is_not_traced(dut: Dut) -> None:
    """Parada, instruções injetadas, passo e retomada."""
    observer = Observer(dut)

    def script(dbg: Debugger) -> Script:
        yield from dbg.wait(30)
        yield from dbg.halt()
        yield from dbg.wait(SETTLE)
        check_equal(observer.state(), TRCSTATE_DEBUG, "parado")
        yield from dbg.read_gpr(6)
        yield from dbg.read_csr(DPC)
        yield from dbg.write_csr(DCSR, DCSR_STEP)
        for _ in range(3):
            yield from dbg.step()
        yield from dbg.write_csr(DCSR, 0)
        yield from dbg.resume()
        yield from dbg.wait(SETTLE)
        check_equal(observer.state(), TRCSTATE_ON, "retomado")

    recorder = TraceRecorder(dut)
    monitor = RhtiMonitor(dut)
    debugger = Debugger(dut, script)
    await run_program(
        dut,
        loop_program(),
        max_cycles=40000,
        boot_fetch=True,
        monitor=debugger,
    )
    observer.task.cancel()
    monitor.stop()
    check_true(debugger.finished, "the debug script did not finish")
    check_true(observer.debug_cycles > SETTLE, "trcstate DEBUG")
    check_equal(observer.traps, [], "a parada não é interrupção nem exceção")
    for before, after in pairwise(recorder.stop()):
        check_equal(after["pc_rdata"], before["pc_wdata"], "trace chain")


@cocotb.test()
async def test_breakpoint_trigger_is_an_exception(dut: Dut) -> None:
    """A ação de exceção sai como exceção de breakpoint."""
    program, expected = exception_program()
    observer = Observer(dut)
    monitor = RhtiMonitor(dut)
    await run_program(dut, program, max_cycles=20000, boot_fetch=True)
    observer.task.cancel()
    monitor.stop()
    wanted = sum(cause == BREAKPOINT for cause, _, _ in expected)
    check_equal(
        observer.traps.count((EXCEPTION, BREAKPOINT)), wanted, "breakpoints"
    )
    check_equal(observer.debug_cycles, 0, "sem modo de depuração")


@cocotb.test()
async def test_debug_trigger_sets_trcstate(dut: Dut) -> None:
    """A ação de depuração inibe o trace antes da instrução vigiada."""
    observer = Observer(dut)
    recorder = TraceRecorder(dut)
    seen: list[int] = []

    def script(dbg: Debugger) -> Script:
        yield from dbg.halt()
        yield from dbg.write_csr(TSELECT, 0)
        yield from dbg.write_csr(TDATA2, WATCHED_PC)
        yield from dbg.write_csr(
            TDATA1, MCONTROL6 | DMODE | ACT_DEBUG | M | EXECUTE
        )
        seen.append(len(recorder.records))
        yield from dbg.resume()
        while bit(dbg.dut, "o_dbg_halted") == 0:
            yield
        yield from dbg.wait(SETTLE)
        check_equal(cause_of((yield from dbg.read_csr(DCSR))), CAUSE_TRIGGER)
        check_equal((yield from dbg.read_csr(DPC)), WATCHED_PC, "dpc")
        check_equal(observer.state(), TRCSTATE_DEBUG, "parado pelo gatilho")
        seen.append(len(recorder.records))
        yield from dbg.write_csr(TDATA1, 0)
        yield from dbg.resume()

    monitor = RhtiMonitor(dut)
    debugger = Debugger(dut, script)
    await run_program(
        dut,
        loop_program(),
        max_cycles=40000,
        boot_fetch=True,
        monitor=debugger,
    )
    observer.task.cancel()
    monitor.stop()
    check_true(debugger.finished, "the debug script did not finish")
    records = recorder.stop()
    before = [record["pc_rdata"] for record in records[: seen[1]]]
    check_true(
        WATCHED_PC not in before,
        "a instrução vigiada não saiu antes da parada",
    )
    check_equal(
        before[-1], WATCHED_PC - 4, "a última instrução antes do gatilho"
    )
    check_equal(observer.traps, [], "a entrada não é interrupção nem exceção")
