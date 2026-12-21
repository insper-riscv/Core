"""Testes do pmp_fetch, a conferência da PMP sobre a busca.

Uma região NA4 só de leitura cobre uma palavra e o resto é executável:
confere quais palavras de cada instrução são negadas.
"""

from typing import Any, cast

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

ENTRIES = 16
# pmpcfg de uma entrada NA4 travada e só de leitura, e de uma NAPOT de
# qualquer endereço com R, W e X.
NA4_LOCKED_R = 0x91
NAPOT_RWX = 0x1F
DENIED_WORD = 0x104


def _drive(port: object, items: list[int]) -> None:
    """Põe um item por posição de uma porta que é vetor de vetores."""
    cast(Any, port).value = list(reversed(items))


@cocotb.test()
async def test_each_word_of_the_instruction(dut: Dut) -> None:
    """Confere os dois bits de o_denied."""
    empty = [0] * (ENTRIES - 2)
    _drive(dut.i_cfg, [NA4_LOCKED_R, NAPOT_RWX, *empty])
    _drive(dut.i_paddr, [DENIED_WORD >> 2, 0x3FFFFFFF, *empty])
    _drive(dut.i_napot, [0, 0xFFFFFFFF, *empty])
    dut.i_priv_m.value = 1
    cases = (
        (0x100, 4, 0b00),
        (0x102, 4, 0b10),
        (0x102, 2, 0b00),
        (0x104, 4, 0b01),
        (0x106, 4, 0b01),
        (0x108, 4, 0b00),
    )
    for pc, size, denied in cases:
        dut.i_pc.value = pc
        dut.i_pc4.value = pc + size
        await Timer(1, unit="ns")
        check_equal(int(dut.o_denied.value), denied, f"{pc:#x} {size}")
