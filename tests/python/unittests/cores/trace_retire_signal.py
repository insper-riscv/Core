"""Testes do modulo.

Sem Zicsr não há tratador: a exceção é só sinalizada, a instrução é
descartada e o programa segue. O registro dela sai com trap em '1', o
pc seguinte é pc + 4 e nenhuma instrução leva intr.
"""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.cores.trace_check import check_stream
from tests.python.unittests.dut import Dut
from tests.python.utils.rvfi import DRAIN_CYCLES, TraceRecorder

ILLEGAL_WORD = 0xFFFFFFFF
ECALL = 0x73


@cocotb.test()
async def test_signalled_exceptions(dut: Dut) -> None:
    """Verifica o registro das exceções sinalizadas sem Zicsr."""
    program = [
        lui(7, DATA_BASE >> 12),
        addi(5, 0, 21),
        ILLEGAL_WORD,
        addi(6, 5, 21),
        ECALL,
        sw(6, 7, 0),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    recorder = TraceRecorder(dut)
    await run_program(
        dut, program, max_cycles=400, boot_fetch=True, drain=DRAIN_CYCLES
    )
    records = recorder.stop()
    check_stream(records, recorder.counts, handlers=False)
    traps = [record for record in records if record["trap"]]
    check_equal([r["pc_rdata"] for r in traps], [8, 16], "exceções")
    for record in traps:
        check_equal(record["pc_wdata"], record["pc_rdata"] + 4, "pc seguinte")
