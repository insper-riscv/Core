"""Executa um programa no núcleo contra modelos síncronos das memórias.

Os modelos são a memória de instruções, a memória de dados interna e a
porta 2 da memória de instruções.

As memórias de dados respondem no ciclo seguinte ao endereço e mantêm a
saída enquanto o habilitador de leitura está baixo, como as block RAMs
da placa. A memória de instruções responde no mesmo ciclo (na placa ela
é clocada antes do núcleo).
"""

import os
from collections.abc import Callable
from typing import TypedDict, Unpack

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.cores.sdram_stall import (
    SdramSlave,
    bytes_merge,
)
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import RhtiMonitor

DATA_BASE = 0x8000
DONE_ADDR = DATA_BASE + 0x7FC

type Monitor = Callable[[Dut], object]
type Latency = Callable[[int], int]
type Words = dict[int, int]


class RunOptions(TypedDict, total=False):
    """Opções por nome de ``run_program``."""

    imem_data: Words | None
    monitor: Monitor | None
    sdram: Words | None
    sdram_stall: Latency | None
    imem: Words
    imem_port_value: int | None
    ic_latency: Latency | None
    sdram_error: Callable[[int], bool] | None
    boot_fetch: bool
    drain: int
    done_addr: int


OPTIONS = {
    "imem_data",
    "monitor",
    "sdram",
    "sdram_stall",
    "imem",
    "imem_port_value",
    "ic_latency",
    "sdram_error",
    "boot_fetch",
    "drain",
    "done_addr",
}
DATA_PORTS = (
    "i_ext_rdata",
    "i_boot_memory_data",
    "i_imem_data",
    "i_imem_data2",
    "i_dmem_rdata",
)


class _DataMemories:
    """Modelos síncronos da memória de dados e da porta 2 de instruções.

    Parameters
    ----------
    imem_data : dict[int, int]
        Conteúdo da memória de instruções, como {endereço: palavra}. A
        memória de dados começa vazia.
    """

    def __init__(self, imem_data: Words) -> None:
        self.dmem: Words = {}
        self.imem_data = imem_data
        self.dmem_q = self.imem_q = 0
        self.dmem_next: int | None = None
        self.imem_next: int | None = None

    def present(self, dut: Dut) -> None:
        """Mostra os dados capturados no ciclo anterior.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        if self.dmem_next is not None:
            self.dmem_q = self.dmem_next
        if self.imem_next is not None:
            self.imem_q = self.imem_next
        self.dmem_next = self.imem_next = None
        dut.i_dmem_rdata.value = self.dmem_q
        dut.i_imem_data2.value = self.imem_q

    def capture(self, dut: Dut) -> None:
        """Aplica as escritas e captura as leituras deste ciclo.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        if int(dut.o_dmem_en.value):
            addr = int(dut.o_dmem_addr.value) & ~3
            if int(dut.o_dmem_wren.value):
                self.dmem[addr] = bytes_merge(
                    self.dmem.get(addr, 0),
                    int(dut.o_dmem_wdata.value),
                    int(dut.o_dmem_byteena.value),
                )
            if int(dut.o_dmem_rden.value):
                self.dmem_next = self.dmem.get(addr, 0)
        if int(dut.o_imem_rden2.value):
            addr = int(dut.o_imem_addr2.value) & ~3
            self.imem_next = self.imem_data.get(addr, 0)


class _IcWait:
    """Cache de instruções que espera ciclos por endereço novo.

    A espera de um endereço corre mesmo que o núcleo mude de endereço
    enquanto isso (o PC segue e volta à instrução sem resposta): o
    endereço pronto responde quando o PC volta a ele.

    Parameters
    ----------
    latency_for : callable
        Função que dá, para o n-ésimo endereço novo, os ciclos de
        espera ``latency_for(n)``.
    """

    def __init__(self, latency_for: Latency) -> None:
        self.latency_for = latency_for
        self.last_addr: int | None = None
        self.pending: int | None = None
        self.wait = 0
        self.done: int | None = None
        self.fetches = 0

    def drive(self, dut: Dut) -> None:
        """Responde i_ic_ready desta busca, segurando-o na espera.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        if int(dut.o_ic_sel.value) != 1:
            self.last_addr = None
            dut.i_ic_ready.value = 1
            return
        addr = int(dut.o_if_addr.value) & ~3
        if addr != self.last_addr:
            self.last_addr = addr
            if addr != self.done and self.pending is None:
                self.pending = addr
                self.wait = self.latency_for(self.fetches)
                self.fetches += 1
        if self.pending is not None:
            if self.wait == 0:
                self.done, self.pending = self.pending, None
            else:
                self.wait -= 1
        dut.i_ic_ready.value = int(addr == self.done)


def _models(
    dut: Dut, program: list[int], options: RunOptions
) -> tuple[Words, _DataMemories, SdramSlave | None]:
    """Monta os modelos de memória que as opções pedem.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    program : list[int]
        Palavras do programa, a partir do endereço 0.
    options : RunOptions
        Opções de ``run_program``.

    Returns
    -------
    tuple
        Memória de instruções, modelos de dados e escravo da SDRAM
        (``None`` sem SDRAM).

    Raises
    ------
    TypeError
        Se houver opção desconhecida.
    """
    unknown = options.keys() - OPTIONS
    if unknown:
        raise TypeError(f"unknown run_program options: {sorted(unknown)}")
    default_imem = {4 * i: w for i, w in enumerate(program)}
    imem = options.get("imem", default_imem)
    memories = _DataMemories(options.get("imem_data") or {})
    sdram = options.get("sdram")
    slave = None
    if sdram is not None:
        slave = SdramSlave(
            dut,
            sdram,
            options.get("sdram_stall"),
            options.get("sdram_error"),
        )
    return imem, memories, slave


async def _start(dut: Dut, with_sdram: bool, first_word: int = 0) -> None:
    """Reseta o núcleo com o clock rodando e as portas de dados zeradas.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    with_sdram : bool
        Verdadeiro se há escravo da SDRAM (``i_ext_ready`` começa em 0).
    first_word : int
        Palavra entregue nas portas de instrução durante o reset.
    """
    dut.i_rst.value = 1
    for port in DATA_PORTS:
        getattr(dut, port).value = 0
    for port in ("i_boot_memory_data", "i_imem_data"):
        getattr(dut, port).value = first_word
    dut.i_ext_ready.value = 0 if with_sdram else 1
    dut.i_ext_error.value = 0
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0


def _drive_fetch(
    dut: Dut, imem: dict[int, int], imem_port_value: int | None
) -> None:
    """Responde a busca de instrução deste ciclo.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    imem : dict[int, int]
        Memória de instruções, como {endereço: palavra}.
    imem_port_value : int or None
        Valor forçado em ``i_imem_data``; ``None`` usa a instrução.
    """
    word = imem.get(int(dut.o_if_addr.value) & ~3, 0)
    dut.i_boot_memory_data.value = word
    dut.i_imem_data.value = (
        word if imem_port_value is None else imem_port_value
    )
    dut.i_ic_data.value = word


async def _serve(
    dut: Dut,
    memories: _DataMemories,
    slave: SdramSlave | None,
    ic_wait: _IcWait | None,
) -> None:
    """Atende a cache de instruções e os dados deste ciclo.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    memories : _DataMemories
        Modelos da memória de dados interna e da porta 2 da memória de
        instruções.
    slave : SdramSlave or None
        Escravo da SDRAM, quando há.
    ic_wait : _IcWait or None
        Cache de instruções com espera, quando há.
    """
    if ic_wait is not None:
        ic_wait.drive(dut)
    memories.capture(dut)
    if slave is not None:
        await slave.step()


def _check_rhti(dut: Dut) -> Callable[[], None]:
    """Liga a conferência da RHTI contra o RVFI, com ``CHECK_RHTI``.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.

    Returns
    -------
    Callable
        Encerra a conferência no fim do programa.
    """
    if os.environ.get("CHECK_RHTI") != "1":
        return lambda: None
    return RhtiMonitor(dut).stop


def _ic_wait(options: RunOptions) -> _IcWait | None:
    """Monta a espera da cache de instruções, quando pedida."""
    ic_latency = options.get("ic_latency")
    return None if ic_latency is None else _IcWait(ic_latency)


async def run_program(
    dut: Dut,
    program: list[int],
    max_cycles: int = 4000,
    **options: Unpack[RunOptions],
) -> dict[int, int]:
    """Roda até o programa gravar 1 em done_addr e devolve os dados.

    A memória de dados volta como {endereço: palavra}. As opções vêm por
    nome.

    ``monitor``, quando dado, é chamado uma vez por ciclo depois que os
    modelos de memória assentaram. ``imem`` (um dict {endereço:
    palavra}) substitui a memória de instruções montada a partir de
    ``program``, para o código ficar em qualquer endereço; a palavra
    também vai à porta da cache de instruções (``i_ic_data``).
    ``imem`` (um dict {endereço: palavra}) é a memória de instruções
    atrás da porta 2. ``imem_port_value``, quando dado, é aplicado em
    ``i_imem_data`` no lugar da instrução, para mostrar que a busca não
    o usa. ``sdram`` (um dict {endereço: palavra}) liga um escravo para
    a janela da SDRAM; ``sdram_stall(n)`` dá os ciclos de parada do
    n-ésimo acesso e ``sdram_error(endereço)`` faz o acesso a esse
    endereço terminar com ready e erro juntos. O escravo segura
    ``i_ext_ready`` até o núcleo avançar e confirma o dado lido depois
    disso, como a ponte da placa. ``ic_latency(n)`` dá os ciclos de
    espera do n-ésimo endereço novo buscado pela porta da cache de
    instruções (``i_ic_ready``). ``boot_fetch`` entrega a palavra do
    endereço 0 ainda no reset; sem ela o núcleo executa primeiro uma
    palavra zero. ``drain`` mantém os modelos por mais esses ciclos
    depois do fim, para as instruções que ainda estão no pipeline
    saírem. ``done_addr`` troca DONE_ADDR num mapa em que ele não cabe.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    program : list[int]
        Palavras do programa, a partir do endereço 0.
    max_cycles : int
        Limite de ciclos antes de declarar que o programa não terminou.
    **options
        Opções descritas acima.

    Returns
    -------
    dict[int, int]
        Conteúdo da memória de dados ao final, como {endereço: palavra}.
    """
    imem, memories, slave = _models(dut, program, options)
    finish_rhti = _check_rhti(dut)
    monitor = options.get("monitor")
    ic_wait = _ic_wait(options)

    first_word = imem.get(0, 0) if options.get("boot_fetch") else 0
    await _start(dut, slave is not None, first_word)
    drain = options.get("drain", 0)
    done_addr = options.get("done_addr", DONE_ADDR)
    end = max_cycles
    for cycle in range(max_cycles + drain):
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        memories.present(dut)
        _drive_fetch(
            dut,
            imem,
            options.get("imem_port_value"),
        )
        await _serve(dut, memories, slave, ic_wait)
        if monitor is not None:
            monitor(dut)
        if end == max_cycles and memories.dmem.get(done_addr) == 1:
            end = cycle + drain
        if cycle >= end:
            break

    check_equal(memories.dmem.get(done_addr), 1, "the program did not finish")
    finish_rhti()
    return memories.dmem
