"""Testes de FENCE.I com cache de dados write-back.

O store da nova instrução fica sujo na cache.

O núcleo pede o flush à cache de dados, segura o FENCE.I em EX até a
cache responder e só então invalida a cache de instruções. O modelo da
cache de dados mantém os stores sujos até o flush, então a cache de
instruções só traz a nova instrução se o núcleo esperou por ele.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.fence_i import FENCE_I, NOP, run
from tests.python.unittests.dut import Dut


@cocotb.test()
async def test_fence_i_flushes_the_data_cache_first(
    dut: Dut,
) -> None:
    """Verifica que FENCE.I faz o flush da cache de dados primeiro."""
    for latency in (-1, 0, 1, 4, 20):
        dmem, (pulses, flushes) = await run(
            dut, FENCE_I, flush_latency=latency
        )
        check_equal(dmem.get(0x8004), 1, f"first run, flush latency {latency}")
        check_equal(
            dmem.get(0x8000),
            2,
            f"the rewritten instruction did not run (flush latency {latency})",
        )
        check_true(pulses == 1 and flushes == 1, (pulses, flushes))


@cocotb.test()
async def test_without_fence_i_the_dirty_store_is_not_seen(
    dut: Dut,
) -> None:
    """Verifica que sem FENCE.I o store sujo não é visto."""
    dmem, (pulses, flushes) = await run(dut, NOP, flush_latency=4)
    check_equal(dmem.get(0x8000), 1)
    check_true(pulses == 0 and flushes == 0)
