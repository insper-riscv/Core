"""Compara as instruções retiradas (RVFI) com o log de commits do Spike.

Cada retirada vira (modo, pc, instrução), nos dois lados. O núcleo e o
Spike rodam o mesmo ELF, então as duas listas são iguais até o laço
final do programa.
"""

import re
from pathlib import Path

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.dut import Dut, signal

# j . , o laço em que os programas terminam
SELF_JUMP = 0x0000006F
# core   0: 3 0x00000000 (0x0400006f) ...
COMMIT = re.compile(r"core +\d+: (\d) 0x([0-9a-f]+) \(0x([0-9a-f]+)\)")

type Retired = tuple[int, int, int]


class Recorder:
    """Guarda o que o núcleo retira, lido de o_trace a cada ciclo."""

    def __init__(self) -> None:
        self.records: list[Retired] = []

    def sample(self, dut: Dut) -> None:
        """Acrescenta a retirada deste ciclo, quando há.

        Parameters
        ----------
        dut : Dut
            Núcleo com o generic rvfi_trace.
        """
        if int(signal(dut, "o_trace.valid").value):
            self.records.append(
                (
                    int(signal(dut, "o_trace.mode").value),
                    int(signal(dut, "o_trace.pc_rdata").value),
                    int(signal(dut, "o_trace.insn").value),
                )
            )


def spike_commits(log: Path) -> list[Retired]:
    """Leia o log de ``--log-commits`` a partir do endereço 0.

    As instruções anteriores são as da ROM de partida do Spike.

    Parameters
    ----------
    log : Path
        Arquivo do log.

    Returns
    -------
    list[tuple[int, int, int]]
        Modo, pc e instrução de cada retirada.
    """
    records = [
        (int(mode), int(pc, 16), int(insn, 16))
        for mode, pc, insn in COMMIT.findall(log.read_text("utf-8"))
    ]
    start = next((i for i, r in enumerate(records) if r[1] == 0), 0)
    return records[start:]


def _until_the_end(records: list[Retired]) -> list[Retired]:
    """Corte a lista no laço final.

    Parameters
    ----------
    records : list[tuple[int, int, int]]
        Retiradas.

    Returns
    -------
    list[tuple[int, int, int]]
        Retiradas antes do primeiro ``j .``.
    """
    end = next(
        (i for i, r in enumerate(records) if r[2] == SELF_JUMP), len(records)
    )
    return records[:end]


def check_retired(recorder: Recorder, log: Path) -> None:
    """Confira modo, pc e instrução de cada retirada contra o Spike.

    Parameters
    ----------
    recorder : Recorder
        O que o núcleo retirou.
    log : Path
        Log de commits do Spike.
    """
    core = _until_the_end(recorder.records)
    spike = _until_the_end(spike_commits(log))
    for index, (got, want) in enumerate(zip(core, spike, strict=False)):
        check_true(
            got == want,
            f"retirada {index}: núcleo (modo {got[0]}, pc {got[1]:x},"
            f" {got[2]:08x}), Spike (modo {want[0]}, pc {want[1]:x},"
            f" {want[2]:08x})",
        )
    check_equal(len(core), len(spike), "quantidade de retiradas")
    check_true(len(core) > 0, "nenhuma retirada comparada")
