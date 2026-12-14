"""Testes de stage_if com endereço físico de 14 bits.

Um PC acima de 14 bits não vai à cache de instruções nem executa a
instrução do endereço cortado: a palavra entregue é zero, uma
codificação ilegal.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.core.stage_if import apply, start, step
from tests.python.unittests.dut import Dut


@cocotb.test()
async def test_pc_above_the_space_reads_zero(dut: Dut) -> None:
    """Cheque o PC que, cortado, cairia nas instruções."""
    await start(dut)
    for target in (0x4400, 0x40000400, 0xFFFFC000):
        await step(dut, {"trap_take": 1, "redirect_pc": target})
        await apply(dut, {})
        await Timer(1, unit="ns")
        check_equal(int(dut.o_pc.value), target)
        check_equal(int(dut.o_instr.value), 0)
        check_equal(int(dut.o_ic_sel.value), 0)
