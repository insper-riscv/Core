"""Testes do zihintpause_decode.

A extensao Zihintpause reivindica a palavra de pause
(FENCE com pred = W, succ = 0, rs1 = rd = x0) e nenhuma outra.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal

PAUSE = 0x0100000F
FENCE_RW_RW = 0x0330000F
FENCE_I = 0x0000100F


async def _is_hint(dut: Dut, instr: int):
    dut.i_instr.value = instr
    await Timer(1, unit="ns")
    check_equal(
        int(signal(dut, "o_dec.claim").value), 0, "dica nao reivindica"
    )
    return int(signal(dut, "o_dec.hint").value)


@cocotb.test()
async def test_manual_reference_encoding(dut: Dut) -> None:
    """Verifica a codificação de referência do manual.

    pause é a palavra 0x0100000F.
    """
    check_equal(await _is_hint(dut, PAUSE), 1, "pause")


@cocotb.test()
async def test_leaves_everything_else_alone(dut: Dut) -> None:
    """Verifica que todo o resto é deixado em paz.

    Inverter qualquer bit da palavra pause desfaz a reivindicação, e as
    outras formas de FENCE não são dicas.
    """
    for bit in range(32):
        got = await _is_hint(dut, PAUSE ^ (1 << bit))
        check_equal(got, 0, f"bit {bit}")
    for instr in (FENCE_RW_RW, FENCE_I, 0x00000013):
        check_equal(await _is_hint(dut, instr), 0, f"{instr:#x}")
