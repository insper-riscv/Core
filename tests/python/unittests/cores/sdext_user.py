"""Testes do modo de depuração com o modo U e a Zca.

O programa entra no modo U e conta num laço com um cm.mva01s, um
cm.jt (salto por tabela) e um FENCE.I, que o passo a passo não pode
executar junto da instrução anterior. O depurador
para o hart no modo U, anda passo a passo, usa CSRs de máquina no
modo de depuração e retoma no modo U, o que o ECALL do fim prova pela
causa.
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
    CAUSE_EBREAK,
    CAUSE_STEP,
    DCSR,
    DCSR_EBREAKU,
    DCSR_STEP,
    DPC,
    EBREAK,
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
    sw,
)
from tests.python.unittests.dut import Dut

MEPC = 0x341
MCAUSE = 0x342
MSCRATCH = 0x340
USER_ECALL_CAUSE = 8
BRANCH_NOT_EQUAL = 1
ITERATIONS = 200
# cm.mva01s s0, s1 e cm.jt 0 na mesma palavra.
CM_MVA01S_CM_JT = 0xA002AC66
JVT = 0x017
# Palavra da tabela de saltos do cm.jt, alinhada a 64 bytes.
TABLE_WORD = 96
FENCE_I = 0x0000100F
HANDLER_WORD = 64
USER_WORD = 16
# Palavras do laço do modo U: addi, a palavra de 16 bits, fence.i e bne.
LOOP = USER_WORD + 1
LOOP_PCS = (4 * LOOP, 4 * LOOP + 4, 4 * LOOP + 6, 4 * LOOP + 8, 4 * LOOP + 12)


def program() -> list[int]:
    """Monta o programa.

    Returns
    -------
    list of int
        Palavras a partir do endereço 0.
    """
    machine = [
        NOP,
        lui(7, DATA_BASE >> 12),
        addi(13, 0, HANDLER_WORD * 4),
        csrrw(0, MTVEC, 13),
        addi(10, 0, USER_WORD * 4),
        csrrw(0, MEPC, 10),
        addi(10, 0, TABLE_WORD * 4),
        csrrw(0, JVT, 10),
        # mstatus.MPP sai do reset em U.
        MRET,
    ]
    machine += [NOP] * (USER_WORD - len(machine))
    user = [
        addi(5, 0, 0),
        addi(5, 5, 1),
        CM_MVA01S_CM_JT,
        FENCE_I,
        b_type(BRANCH_NOT_EQUAL, 5, 6, -12),
        EBREAK,
        ECALL,
    ]
    words = machine + user
    words += [NOP] * (HANDLER_WORD - len(words))
    table = [NOP] * (TABLE_WORD - HANDLER_WORD)
    # A entrada 0 da tabela leva ao FENCE.I, a palavra seguinte.
    table.append(4 * (LOOP + 2))
    handler = [
        sw(5, 7, 0),
        csrrs(10, MCAUSE, 0),
        sw(10, 7, 4),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    used = len(handler)
    words += handler + table[used:]
    return words


@cocotb.test()
async def test_debug_a_user_mode_program(dut: Dut) -> None:
    """Parada, passo, EBREAK e retomada num programa do modo U."""

    def script(dbg: Debugger) -> Script:
        yield from dbg.halt()
        yield from dbg.write_gpr(6, ITERATIONS)
        yield from dbg.write_csr(DCSR, DCSR_EBREAKU)
        yield from dbg.resume()
        yield from dbg.wait(80)
        yield from dbg.halt()
        dcsr = yield from dbg.read_csr(DCSR)
        check_equal(dcsr & 3, 0, "halted in user mode")
        # No modo de depuração os CSRs de máquina são acessíveis.
        yield from dbg.write_csr(MSCRATCH, 0x600D)
        check_equal((yield from dbg.read_csr(MSCRATCH)), 0x600D)
        yield from dbg.write_csr(DCSR, DCSR_STEP | DCSR_EBREAKU)
        pc = yield from dbg.read_csr(DPC)
        check_true(pc in LOOP_PCS, hex(pc))
        seen: set[int] = set()
        for _ in range(2 * len(LOOP_PCS)):
            after = yield from dbg.step()
            wanted = LOOP_PCS[(LOOP_PCS.index(pc) + 1) % len(LOOP_PCS)]
            check_equal(after, wanted, f"next pc of {pc:#x}")
            dcsr = yield from dbg.read_csr(DCSR)
            check_equal((cause_of(dcsr), dcsr & 3), (CAUSE_STEP, 0))
            seen.add(after)
            pc = after
        check_equal(seen, set(LOOP_PCS))
        yield from dbg.write_csr(DCSR, DCSR_EBREAKU)
        yield from dbg.resume()
        yield from dbg.until("o_dbg_halted")
        dcsr = yield from dbg.read_csr(DCSR)
        check_equal((cause_of(dcsr), dcsr & 3), (CAUSE_EBREAK, 0))
        yield from dbg.write_csr(DPC, (yield from dbg.read_csr(DPC)) + 4)
        yield from dbg.resume()

    debugger = Debugger(dut, script)
    memory = await run_program(
        dut, program(), max_cycles=40000, boot_fetch=True, monitor=debugger
    )
    check_true(debugger.finished, "the debug script did not finish")
    check_equal(memory.get(DATA_BASE), ITERATIONS)
    check_equal(memory.get(DATA_BASE + 4), USER_ECALL_CAUSE)
