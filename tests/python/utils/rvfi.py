"""Coleta do registro de instruções retiradas (porta ``o_trace``).

O ``TraceRecorder`` amostra ``o_trace`` na borda de descida de cada
ciclo, com os sinais estáveis, e guarda um registro por ciclo com
``valid`` ou ``trap`` em '1'. O leiaute dos campos está em
docs/pt-br/pipeline/TRACE.md.
"""

from typing import Any

import cocotb
from cocotb.triggers import FallingEdge

# Campos do registro, na ordem do record trace_t.
FIELDS = (
    "valid",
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
# Ciclos que o arnês roda depois do fim para as instruções que ainda
# estão no pipeline chegarem a WB (opção ``drain``).
DRAIN_CYCLES = 8

type Record = dict[str, int]


class TraceRecorder:
    """Guarda as instruções retiradas enquanto o núcleo roda.

    Parameters
    ----------
    dut : Any
        Núcleo sob teste, com ``has_trace`` em verdadeiro.
    """

    def __init__(self, dut: Any) -> None:
        self.dut = dut
        self.records: list[Record] = []
        names = ("o_retire", "mem_trap_take", "ex_trace_trap")
        self.counts: dict[str, int] = dict.fromkeys(names, 0)
        self.task = cocotb.start_soon(self._sample())

    async def _sample(self) -> None:
        """Amostra a porta e os pulsos de controle a cada ciclo."""
        while True:
            await FallingEdge(self.dut.i_clk)
            if str(self.dut.i_rst.value) != "0":
                continue
            for name in self.counts:
                signal = getattr(self.dut, name)
                self.counts[name] += str(signal.value) == "1"
            trace = self.dut.o_trace
            if "1" not in (str(trace.valid.value), str(trace.trap.value)):
                continue
            self.records.append(
                {name: int(getattr(trace, name).value) for name in FIELDS}
            )

    def stop(self) -> list[Record]:
        """Para a coleta.

        Returns
        -------
        list[dict[str, int]]
            Os registros, na ordem de retirada.
        """
        self.task.cancel()
        return self.records
