"""Coleta do registro de instruções retiradas (porta ``o_trace``).

O ``TraceRecorder`` amostra ``o_trace`` na borda de descida de cada
ciclo, com os sinais estáveis, e guarda um registro por ciclo com
``valid`` ou ``trap`` em '1'. O ``write_trace`` grava os registros no
arquivo de texto que o ``riscv-tools trace-compare`` lê. O leiaute dos
campos e o formato do arquivo estão em docs/pt-br/pipeline/TRACE.md.
"""

from pathlib import Path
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
# Dígitos hexadecimais de cada coluna do arquivo, na ordem de FIELDS.
HEX_DIGITS = (1, 8, 1, 1, 1, 1, 1, 2, 2, 8, 8, 2, 8, 8, 8, 8, 1, 1, 8, 8)
# Dígitos da coluna order, o contador de linhas.
ORDER_DIGITS = 16
# Ciclos que o arnês roda depois do fim para as instruções que ainda
# estão no pipeline chegarem a WB (opção ``drain``).
DRAIN_CYCLES = 8

type Record = dict[str, int]


def format_line(order: int, record: Record) -> str:
    """Monta a linha do arquivo de um registro.

    Parameters
    ----------
    order : int
        Número da linha, a partir de 0.
    record : dict[str, int]
        Registro amostrado da porta.

    Returns
    -------
    str
        As 21 colunas em hexadecimal, separadas por um espaço, sem o
        fim de linha.
    """
    columns = [f"{order:0{ORDER_DIGITS}x}"]
    columns += [
        f"{record[name]:0{digits}x}"
        for name, digits in zip(FIELDS, HEX_DIGITS, strict=True)
    ]
    return " ".join(columns)


def write_trace(path: Path, records: list[Record]) -> None:
    """Grava o arquivo de trace, uma linha por registro.

    Parameters
    ----------
    path : Path
        Arquivo de saída, sobrescrito se existir.
    records : list[dict[str, int]]
        Registros na ordem de retirada.
    """
    lines = (format_line(order, rec) for order, rec in enumerate(records))
    path.write_text("".join(f"{line}\n" for line in lines), encoding="utf-8")


class TraceRecorder:
    """Guarda as instruções retiradas enquanto o núcleo roda.

    Parameters
    ----------
    dut : Any
        Núcleo sob teste, com ``rvfi_trace`` em verdadeiro.
    """

    def __init__(self, dut: Any) -> None:
        self.dut = dut
        self.records: list[Record] = []
        names = ("o_retire", "mem_trap_take", "ex_trace_trap")
        # Um topo que embrulha o núcleo não expõe os sinais internos.
        self.counts: dict[str, int] = dict.fromkeys(
            (name for name in names if hasattr(dut, name)), 0
        )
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
