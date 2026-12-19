"""Testes do módulo fetch_early.

Busca com o endereço adiantado perante as memórias (early_fetch_addr): a
memória de instruções e a cache leem, na borda do clock do núcleo, o
endereço que o PC terá no próximo ciclo (o_if_addr_nx). O modelo abaixo
faz o que a block RAM da placa faz: amostra esse endereço antes da
borda e mostra a palavra depois dela. Após um desvio tomado, um salto
ou um trap, a palavra desse ciclo é a sequencial, com um ready que diz
que ela é válida (o acerto da cache no endereço errado), e o núcleo
precisa descartá-la e esperar pelo destino.

Toda latência deve dar o mesmo resultado arquitetural que o núcleo sem
ela.
"""

from collections.abc import Callable
from types import SimpleNamespace
from typing import cast, override

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import Prng, check_equal, check_true
from tests.python.unittests.cores.fetch_stall import (
    EXPECTED_DMEM,
    Model,
    check,
)
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import monitor_if_enabled

SDRAM_BASE = 0x40000000
DONE_ADDR = 0x807C
MAX_CYCLES = 6000
INPUTS = (
    "boot_memory_data",
    "imem_data",
    "imem_data2",
    "dmem_rdata",
    "ic_data",
    "ic_ready",
)


class _SampledView:
    """O núcleo como o modelo de busca travada o enxerga.

    O endereço de busca é o amostrado, e a cache é selecionada acima
    da base da SDRAM.

    Parameters
    ----------
    dut : Dut
        Instância sob teste.
    addr : int
        Endereço mostrado como endereço de busca.
    """

    def __init__(self, dut: Dut, addr: int) -> None:
        self._dut = dut
        self.o_if_addr = SimpleNamespace(value=addr)
        self.o_ic_sel = SimpleNamespace(value=int(addr >= SDRAM_BASE))

    def __getattr__(self, name: str) -> object:
        """Todo o resto é sinal do núcleo."""
        return getattr(self._dut, name)


class _EarlyModel(Model):
    """A busca responde pelo endereço amostrado na última borda.

    Parameters
    ----------
    latency_for : Callable[[int], int]
        Dá os ciclos de espera do n-ésimo novo endereço de busca.
    """

    def __init__(self, latency_for: Callable[[int], int]) -> None:
        super().__init__(latency_for)
        self.sampled = 0

    @override
    def serve_fetch(self, dut: Dut) -> None:
        """Mostra a palavra do endereço amostrado antes da borda.

        Parameters
        ----------
        dut : Dut
            Instância sob teste.
        """
        super().serve_fetch(cast("Dut", _SampledView(dut, self.sampled)))


async def run(
    dut: Dut, latency_for: Callable[[int], int]
) -> tuple[dict[int, int], int, int, int]:
    """Roda o programa e devolve (dados, buscas, esperas, ciclos).

    Parameters
    ----------
    dut : Dut
        Instância sob teste.
    latency_for : Callable[[int], int]
        Dá os ciclos de espera do n-ésimo novo endereço de busca.

    Returns
    -------
    tuple[dict[int, int], int, int, int]
        Conteúdo da memória de dados, buscas, ciclos esperados e ciclos
        totais.
    """
    model = _EarlyModel(latency_for)

    dut.i_rst.value = 1
    for name in INPUTS:
        getattr(dut, f"i_{name}").value = 0
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    finish_rhti = monitor_if_enabled(dut)
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0

    cycles = 0
    while cycles < MAX_CYCLES:
        cycles += 1
        model.sampled = int(dut.o_if_addr_nx.value) & ~3
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        model.serve_fetch(dut)
        model.serve_dmem(dut)
        if model.dmem.get(DONE_ADDR) == 1:
            break
    finish_rhti()
    return model.dmem, model.fetches, model.waited_cycles, cycles


@cocotb.test()
async def test_no_wait(dut: Dut) -> None:
    """Verifica o programa sem nenhuma espera."""
    dmem, _, waited, _ = await run(dut, lambda _n: 0)
    check(dmem)
    check_equal(waited, 0)


@cocotb.test()
async def test_fixed_latencies(dut: Dut) -> None:
    """Verifica latências fixas."""
    for lat in (1, 2, 3, 7):
        dmem, _fetches, waited, _ = await run(dut, lambda _n, lat=lat: lat)
        check(dmem)
        check_true(waited > 0)


@cocotb.test()
async def test_random_latencies(dut: Dut) -> None:
    """Verifica latências aleatórias."""
    rng = Prng(20261124)
    for _ in range(8):
        r = Prng(rng.getrandbits(32))
        dmem, _, _, _ = await run(
            dut, lambda _n, r=r: r.choice([0, 0, 1, 2, 5])
        )
        check(dmem)


@cocotb.test()
async def test_expected_dmem_is_complete(dut: Dut) -> None:
    """Verifica que o programa deixa toda palavra esperada."""
    dmem, _, _, _ = await run(dut, lambda _n: 0)
    check_equal(
        sorted(a for a in EXPECTED_DMEM if a in dmem), sorted(EXPECTED_DMEM)
    )
