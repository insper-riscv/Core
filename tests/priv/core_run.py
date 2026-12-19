"""Roda no núcleo um programa de tests/priv e compara a assinatura.

Módulo cocotb chamado por tests/priv/run.py, que passa pelo ambiente a
imagem do programa (``PRIV_IMAGE``, palavras de 32 bits a partir
do endereço 0), a assinatura de referência (``PRIV_SIGNATURE``, do
Spike ou da seção .expected) e a de saída (``PRIV_OUTPUT``). Com o
Spike de referência, o log de commits dele (``PRIV_COMMITS``) também é
comparado com o que o núcleo retira (RVFI).
"""

import os
import struct
from pathlib import Path

import cocotb

from tests.priv.retired import Recorder, check_retired
from tests.python.unittests.checks import Prng, check_true
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.dut import Dut

SIGNATURE_BASE = 0x9000
# Onde o programa pede i_nmi e i_irq_timer e liga a varredura.
NMI_REQUEST = 0x8800
TIMER_REQUEST = 0x8804
SWEEP_REQUEST = 0x8808


class Lines:
    """Dirige i_nmi e i_irq_timer conforme as escritas do programa.

    Com a varredura ligada, as duas linhas também sobem em ciclos
    sorteados e ficam altas até o tratador escrever 0 no pedido.
    """

    def __init__(self) -> None:
        self.level = {NMI_REQUEST: 0, TIMER_REQUEST: 0, SWEEP_REQUEST: 0}
        self.random = Prng(0x5EED)
        self.wait = 20
        # Palavras escritas na memória de dados, a assinatura de um
        # programa que não termina.
        self.written: dict[int, int] = {}
        # Endereços de busca vistos com a NMI pedida.
        self.fetched: set[int] = set()

    def __call__(self, dut: Dut) -> None:
        """Aplica a escrita deste ciclo e dirige as linhas.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        if int(dut.o_dmem_en.value) and int(dut.o_dmem_wren.value):
            address = int(dut.o_dmem_addr.value) & ~3
            self.written[address] = int(dut.o_dmem_wdata.value)
            if address in self.level:
                self.level[address] = int(dut.o_dmem_wdata.value) & 1
        if self.level[SWEEP_REQUEST]:
            self.wait -= 1
            if self.wait <= 0:
                line = (NMI_REQUEST, TIMER_REQUEST)[self.random.randrange(2)]
                self.level[line] = 1
                self.wait = 20 + self.random.randrange(120)
        if self.level[NMI_REQUEST]:
            self.fetched.add(int(dut.o_if_addr.value))
        dut.i_nmi.value = self.level[NMI_REQUEST]
        dut.i_irq_timer.value = self.level[TIMER_REQUEST]


@cocotb.test()
async def test_signature_matches_spike(dut: Dut) -> None:
    """Compara a assinatura do núcleo com a de referência.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.

    Raises
    ------
    AssertionError
        Se alguma palavra diferir.
    """
    data = Path(os.environ["PRIV_IMAGE"]).read_bytes()
    data += bytes(-len(data) % 4)
    words = [w for (w,) in struct.iter_unpack("<I", data)]
    image = {4 * i: w for i, w in enumerate(words)}
    for port in ("i_nmi", "i_irq_timer", "i_irq_software", "i_irq_external"):
        getattr(dut, port).value = 0
    driver = Lines()
    # o log de commits existe quando a referência é o Spike
    log = os.environ.get("PRIV_COMMITS", "")
    recorder = Recorder()

    def monitor(dut: Dut) -> None:
        driver(dut)
        if log:
            recorder.sample(dut)

    try:
        memory = await run_program(
            dut,
            words,
            max_cycles=60000,
            imem_data=image,
            boot_fetch=True,
            monitor=monitor,
            drain=40,
        )
    except AssertionError:
        partial = [
            driver.written.get(SIGNATURE_BASE + 4 * i, 0) for i in range(512)
        ]
        text = "".join(f"{w:08x}\n" for w in partial)
        Path(os.environ["PRIV_OUTPUT"]).write_text(text, "utf-8")
        raise
    _compare(memory, driver.fetched)
    if log:
        check_retired(recorder, Path(log))


def _compare(memory: dict[int, int], fetched: set[int]) -> None:
    """Confere a assinatura e os endereços de busca depois da NMI.

    Parameters
    ----------
    memory : dict of {int: int}
        Memória de dados ao final.
    fetched : set of int
        Endereços de busca vistos com a NMI pedida.
    """
    lines = Path(os.environ["PRIV_SIGNATURE"]).read_text("utf-8").split()
    expected = [int(line, 16) for line in lines]
    got = [memory.get(SIGNATURE_BASE + 4 * i, 0) for i in range(len(expected))]
    Path(os.environ["PRIV_OUTPUT"]).write_text(
        "".join(f"{w:08x}\n" for w in got), "utf-8"
    )
    wrong = [
        f"word {i}: core {g:08x}, expected {e:08x}"
        for i, (g, e) in enumerate(zip(got, expected, strict=True))
        if g != e
    ]
    report = f"{len(wrong)} differences; " + "; ".join(wrong[:8])
    check_true(not wrong, report)
    # Os endereços que a busca precisa ter visitado depois da NMI.
    wanted = [int(a, 0) for a in os.environ.get("PRIV_FETCH", "").split()]
    missing = [hex(a) for a in wanted if a not in fetched]
    check_true(not missing, f"no fetch of {missing} after the NMI")
