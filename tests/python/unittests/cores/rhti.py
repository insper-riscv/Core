"""Testes da RHTI num programa dirigido.

Um programa passa por cada tipo de salto, por um desvio tomado e outro
não, pelos três acessos a CSR e por um trecho no modo usuário. O teste
confere o ``itype``, o ``sijump`` e o privilégio de cada endereço e os
acessos a CSR; o monitor de ``run_program`` confere cada evento contra o
RVFI.
"""

from typing import Any

import cocotb
from cocotb.task import Task

from tests.python.unittests.checks import check_equal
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
from tests.python.unittests.cores.irq_common import (
    ECALL,
    MSCRATCH,
    jal,
    jalr,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    b_type,
    i_type,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.cores.trace_retire import Program
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import RhtiMonitor, read, watch

MSTATUS, MEPC = 0x300, 0x341
HANDLER = 0x400
MACHINE, USER = 3, 0
# itype da exceção e da interrupção.
TRAPS = (1, 2)
CSR_READWRITE, CSR_READSET, CSR_READCLEAR = 4, 5, 6
# Nome do caso, itype esperado e sijump.
JUMPS = (
    ("call", 9, 0),
    ("jump", 11, 0),
    ("other", 15, 0),
    ("call_register", 8, 0),
    ("jump_register", 10, 0),
    ("swap", 12, 0),
    ("return", 13, 0),
    ("other_register", 14, 0),
    ("call_sequential", 8, 1),
    ("jump_sequential", 10, 1),
    ("jump_x0_base", 11, 0),
    ("beq_not_taken", 4, 0),
    ("bne_taken", 5, 0),
)


def auipc(rd: int, imm: int) -> int:
    """Codifica a instrução auipc.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    imm : int
        Os 20 bits altos.

    Returns
    -------
    int
        A palavra.
    """
    return (imm << 12) | (rd << 7) | 0x17


def _register_jump(prog: Program, name: str, rd: int, base: int) -> None:
    """Salta, por um registrador, sobre a instrução seguinte.

    A base recebe o destino por um ``addi``, que não deixa o salto
    inferível.
    """
    target = 4 * (len(prog.words) + 3)
    prog.emit(addi(base, 0, target))
    prog.emit(jalr(rd, base, 0), name)
    prog.emit(NOP)


def _sequential_jump(prog: Program, name: str, rd: int, base: int) -> None:
    """Salta sobre a instrução seguinte com a base de um ``auipc``."""
    prog.emit(auipc(base, 0))
    prog.emit(jalr(rd, base, 12), name)
    prog.emit(NOP)


def build() -> Program:
    """Monta o programa dirigido.

    Returns
    -------
    Program
        O programa, com os endereços dos casos.
    """
    prog = Program()
    prog.emit(lui(7, DATA_BASE >> 12))
    prog.emit(addi(5, 0, HANDLER))
    prog.emit(csrrw(0, MTVEC, 5))
    for name, rd in (("call", 1), ("jump", 0), ("other", 3)):
        prog.emit(jal(rd, 8), name)
        prog.emit(NOP)
    _register_jump(prog, "call_register", 1, 8)
    _register_jump(prog, "jump_register", 0, 8)
    _register_jump(prog, "swap", 1, 5)
    _register_jump(prog, "return", 0, 1)
    _register_jump(prog, "other_register", 3, 8)
    _sequential_jump(prog, "call_sequential", 1, 1)
    _sequential_jump(prog, "jump_sequential", 0, 6)
    prog.emit(jalr(0, 0, 4 * (len(prog.words) + 2)), "jump_x0_base")
    prog.emit(NOP)
    prog.emit(b_type(1, 0, 0, 8), "beq_not_taken")
    prog.emit(b_type(1, 0, 7, 8), "bne_taken")
    prog.emit(NOP)
    prog.emit(addi(9, 0, 0x55))
    prog.emit(csrrw(10, MSCRATCH, 9), "csrrw")
    prog.emit(csrrs(11, MSCRATCH, 9), "csrrs")
    # csrrci com o imediato 5.
    prog.emit(i_type(0x73, 12, 7, 5, MSCRATCH), "csrrci")
    # Volta do tratador no modo usuário: mstatus zerado dá MPP em U.
    user = 4 * (len(prog.words) + 4)
    prog.emit(addi(13, 0, user))
    prog.emit(csrrw(0, MEPC, 13))
    prog.emit(csrrw(0, MSTATUS, 0))
    prog.emit(MRET, "mret")
    prog.emit(addi(14, 0, 1), "user")
    prog.emit(ECALL, "ecall")
    prog.words += [NOP] * (HANDLER // 4 - len(prog.words))
    prog.at["handler"] = HANDLER
    prog.emit(addi(16, 0, 1), "handler")
    prog.emit(sw(16, 7, DONE_ADDR - DATA_BASE))
    prog.emit(jal_self())
    return prog


def _record_events(
    dut: Any,
    instructions: dict[int, tuple[int, ...]],
    accesses: dict[int, tuple[int, ...]],
) -> Task[None]:
    """Guarda, por endereço, os eventos de instrução e de dados."""

    def sample() -> None:
        rhti, data = dut.o_rhti, dut.o_rhti_data
        address, retired, itype = read(rhti, "iaddr", "iretire", "itype")
        if retired or itype in TRAPS:
            instructions[address] = read(
                rhti, "itype", "sijump", "priv", "cause"
            )
        if str(data.dretire.value) == "1":
            accesses[address] = read(data, "dtype", "daddr", "data")

    return watch(dut, sample)


@cocotb.test()
async def test_every_instruction_type(dut: Dut) -> None:
    """Verifica o tipo, o sijump, o privilégio e os acessos a CSR."""
    prog = build()
    seen: dict[int, tuple[int, ...]] = {}
    accesses: dict[int, tuple[int, ...]] = {}
    events = _record_events(dut, seen, accesses)
    monitor = RhtiMonitor(dut)
    await run_program(dut, prog.words, boot_fetch=True, drain=8)
    monitor.stop()
    events.cancel()
    at = prog.at
    for name, itype, sequential in JUMPS:
        check_equal(seen[at[name]][:3], (itype, sequential, MACHINE), name)
    check_equal(seen[at["mret"]][0], 3, "mret")
    check_equal(seen[at["user"]][2], USER, "privilégio em U")
    check_equal(seen[at["ecall"]][0], 1, "ecall é exceção")
    check_equal(seen[at["ecall"]][2:], (USER, 8), "modo e causa do ecall")
    check_equal(seen[at["handler"]][2], MACHINE, "tratador em M")
    expected = {
        # (dtype, número do CSR, valor lido na alta e operando na baixa)
        "csrrw": (CSR_READWRITE, MSCRATCH, 0x55),
        "csrrs": (CSR_READSET, MSCRATCH, (0x55 << 32) | 0x55),
        "csrrci": (CSR_READCLEAR, MSCRATCH, (0x55 << 32) | 5),
    }
    for name, access in expected.items():
        check_equal(accesses[at[name]], access, name)
