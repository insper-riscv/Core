"""Testes das falhas de acesso acima de 14 bits em stage_mem.

Com a variante narrow_faults do config_pkg, um load ou store acima do
espaço físico gera a falha de acesso e não emite acesso nenhum.
"""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.core.stage_mem_narrow import (
    ABOVE,
    INSIDE,
    access,
    check_silent,
)
from tests.python.unittests.dut import Dut


@cocotb.test()
async def test_access_above_the_space_faults(dut: Dut) -> None:
    """Cheque a causa 5 do load e a causa 7 do store, com o endereço."""
    for above in ABOVE:
        for start in INSIDE:
            for write in (0, 1):
                await access(dut, above | start, write)
                await check_silent(dut)
                check_equal(int(dut.o_trap_take.value), 1)
                check_equal(int(dut.o_trap_cause.value), 7 if write else 5)
                check_equal(int(dut.o_trap_tval.value), above | start)
