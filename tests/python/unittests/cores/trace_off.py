"""Testes do modulo.

Com o generic has_trace em false, a porta o_trace do núcleo fica em
TRACE_NONE: todos os campos do registro RVFI valem zero em todo ciclo,
mesmo com instruções retiradas, loads, stores e desvios.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DONE_ADDR,
    RAM_BASE,
    run_program,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.dut import Dut

# Soma que o programa grava e menor número de retiradas esperado.
SUM = 42
MIN_RETIRED = 6
FIELDS = (
    "valid",
    "order",
    "insn",
    "trap",
    "halt",
    "intr",
    "mode",
    "ixl",
    "rs1_addr",
    "rs2_addr",
    "rs1_rdata",
    "rs2_rdata",
    "rd_addr",
    "rd_wdata",
    "pc_rdata",
    "pc_wdata",
    "mem_addr",
    "mem_rmask",
    "mem_wmask",
    "mem_rdata",
    "mem_wdata",
)


def build() -> list[int]:
    """Monta um programa que retira instruções de vários tipos.

    Returns
    -------
    list[int]
        Palavras do programa: aritmética, store, e o fim em DONE_ADDR.
    """
    return [
        lui(7, RAM_BASE >> 12),
        addi(5, 0, 21),
        addi(6, 5, 21),
        sw(6, 7, 0),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - RAM_BASE),
        jal_self(),
    ]


@cocotb.test()
async def test_trace_port_stays_zero(dut: Dut) -> None:
    """Verifica que o_trace fica em zero em todo ciclo do programa.

    Conta também as retiradas de o_retire, para mostrar que o programa
    retirou instruções enquanto o registro ficou em zero.
    """
    seen = {"cycles": 0, "retired": 0}

    def monitor(dut: Dut) -> None:
        """Confere todos os campos de o_trace neste ciclo."""
        seen["cycles"] += 1
        seen["retired"] += int(dut.o_retire.value)
        trace = dut.o_trace
        for name in FIELDS:
            value = getattr(trace, name).value
            check_equal(int(value), 0, f"o_trace.{name} nao e zero")

    ram = await run_program(dut, build(), max_cycles=400, monitor=monitor)
    check_equal(ram[RAM_BASE], SUM, "o programa nao rodou")
    check_true(seen["retired"] >= MIN_RETIRED, "nenhuma instrucao retirada")
