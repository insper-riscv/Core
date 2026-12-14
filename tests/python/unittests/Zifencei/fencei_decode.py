"""Testes do fencei_decode, que reivindica somente o FENCE.I."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal

FENCE_I = 0x0000100F
MISC_MEM = 0b0001111


async def _outputs(dut: Dut, instr: int) -> tuple[int, ...]:
    """Aplica a instrução e lê o que o record diz dela."""
    dut.i_instr.value = instr
    await Timer(1, unit="ns")
    return tuple(
        int(signal(dut, name).value)
        for name in (
            "o_dec.claim",
            "o_dec.uses_rs1",
            "o_dec.uses_rs2",
            "o_dec.we_rd",
        )
    )


@cocotb.test()
async def test_claims_fence_i(dut: Dut) -> None:
    """Verifica que o FENCE.I é reivindicado sem registradores."""
    for fields in (0, (31 << 7) | (31 << 15) | (0xFFF << 20)):
        check_equal(await _outputs(dut, FENCE_I | fields), (1, 0, 0, 0))


@cocotb.test()
async def test_leaves_every_other_instruction(dut: Dut) -> None:
    """Verifica que os outros opcodes e funct3 ficam sem dono."""
    for funct3 in range(8):
        for opcode in range(128):
            if (funct3, opcode) == (1, MISC_MEM):
                continue
            got = await _outputs(dut, (funct3 << 12) | opcode)
            check_equal(got[0], 0, f"funct3 {funct3} opcode {opcode}")
