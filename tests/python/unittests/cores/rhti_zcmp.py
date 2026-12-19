"""Testes da interface de dados da RHTI nas instruções do Zcmp.

Roda o programa dos testes do Zcmp e compara os stores que a RHTI
entrega, um a um, com as escritas na porta da memória de dados.
"""

from typing import Any

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.cores.zcmp import PROGRAM
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import RhtiMonitor, read, watch

STORE, MULTI_LOAD, MULTI_STORE = 1, 2, 3


@cocotb.test()
async def test_zcmp_accesses(dut: Dut) -> None:
    """Verifica cada acesso das instruções do Zcmp."""
    words = [int(word, 16) for word in PROGRAM.split()]
    written: list[tuple[int, ...]] = []
    traced: list[tuple[int, int]] = []
    dtypes: set[int] = set()

    def sample() -> None:
        port: Any = dut
        if str(port.o_dmem_wren.value) == "1":
            written.append(read(port, "o_dmem_addr", "o_dmem_wdata"))
        data: Any = port.o_rhti_data
        if str(data.dretire.value) == "1":
            dtype, address, value = read(data, "dtype", "daddr", "data")
            dtypes.add(dtype)
            if dtype in (STORE, MULTI_STORE):
                traced.append((address, value))

    task = watch(dut, sample)
    monitor = RhtiMonitor(dut)
    await run_program(dut, words, boot_fetch=True, drain=8)
    monitor.stop()
    task.cancel()
    check_true({MULTI_LOAD, MULTI_STORE} <= dtypes, f"dtypes {dtypes}")
    check_equal(traced, written, "stores da RHTI e da porta de dados")
