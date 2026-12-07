"""Executa um programa no núcleo contra modelos síncronos das memórias.

Os modelos são a memória de instruções, a RAM interna e a porta 2 da
flash.

As memórias de dados respondem no ciclo seguinte ao endereço e mantêm a
saída enquanto o habilitador de leitura está baixo, como as block RAMs
da placa. A memória de instruções responde no mesmo ciclo (na placa ela
é clocada antes do núcleo).
"""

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

RAM_BASE = 0x8000
DONE_ADDR = RAM_BASE + 0x7FC

type Monitor = Callable[[Dut], object]
type Latency = Callable[[int], int]
type Words = dict[int, int]


class RunOptions(TypedDict, total=False):
    """Opções por nome de ``run_program``."""

    flash: Words | None
    monitor: Monitor | None
    sdram: Words | None
    sdram_stall: Latency | None
    imem: Words
    flash_port_value: int | None
    ic_latency: Latency | None
    sdram_error: Callable[[int], bool] | None


OPTIONS = {
    "flash",
    "monitor",
    "sdram",
    "sdram_stall",
    "imem",
    "flash_port_value",
    "ic_latency",
    "sdram_error",
}
DATA_PORTS = (
    "i_ext_rdata",
    "i_boot_memory_data",
    "i_flash_data",
    "i_flash_data2",
    "i_ram_rdata",
)


class _DataMemories:
    """Modelos síncronos da RAM interna e da porta 2 da flash.

    Parameters
    ----------
    flash : dict[int, int]
        Conteúdo da flash, como {endereço: palavra}. A RAM começa
        vazia.
    """

    def __init__(self, flash: Words) -> None:
        self.ram: Words = {}
        self.flash = flash
        self.ram_q = self.flash_q = 0
        self.ram_next: int | None = None
        self.flash_next: int | None = None

    def present(self, dut: Dut) -> None:
        """Mostra os dados capturados no ciclo anterior.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        if self.ram_next is not None:
            self.ram_q = self.ram_next
        if self.flash_next is not None:
            self.flash_q = self.flash_next
        self.ram_next = self.flash_next = None
        dut.i_ram_rdata.value = self.ram_q
        dut.i_flash_data2.value = self.flash_q

    def capture(self, dut: Dut) -> None:
        """Aplica as escritas e captura as leituras deste ciclo.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        if int(dut.o_ram_en.value):
            addr = int(dut.o_ram_addr.value) & ~3
            if int(dut.o_ram_wren.value):
                self.ram[addr] = bytes_merge(
                    self.ram.get(addr, 0),
                    int(dut.o_ram_wdata.value),
                    int(dut.o_ram_byteena.value),
                )
            if int(dut.o_ram_rden.value):
                self.ram_next = self.ram.get(addr, 0)
        if int(dut.o_flash_rden2.value):
            addr = int(dut.o_flash_addr2.value) & ~3
            self.flash_next = self.flash.get(addr, 0)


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
    memories = _DataMemories(options.get("flash") or {})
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


async def _start(dut: Dut, with_sdram: bool) -> None:
    """Reseta o núcleo com o clock rodando e as portas de dados zeradas.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    with_sdram : bool
        Verdadeiro se há escravo da SDRAM (``i_ext_ready`` começa em 0).
    """
    dut.i_rst.value = 1
    for port in DATA_PORTS:
        getattr(dut, port).value = 0
    dut.i_ext_ready.value = 0 if with_sdram else 1
    dut.i_ext_error.value = 0
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0


def _drive_fetch(
    dut: Dut, imem: dict[int, int], flash_port_value: int | None
) -> None:
    """Responde a busca de instrução deste ciclo.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    imem : dict[int, int]
        Memória de instruções, como {endereço: palavra}.
    flash_port_value : int or None
        Valor forçado em ``i_flash_data``; ``None`` usa a instrução.
    """
    word = imem.get(int(dut.o_if_addr.value) & ~3, 0)
    dut.i_boot_memory_data.value = word
    dut.i_flash_data.value = (
        word if flash_port_value is None else flash_port_value
    )
    dut.i_ic_data.value = word


async def run_program(
    dut: Dut,
    program: list[int],
    max_cycles: int = 4000,
    **options: Unpack[RunOptions],
) -> dict[int, int]:
    """Roda até o programa gravar 1 em DONE_ADDR e devolve a RAM.

    A RAM volta como {endereço: palavra}. As opções vêm por nome.

    ``monitor``, quando dado, é chamado uma vez por ciclo depois que os
    modelos de memória assentaram. ``imem`` (um dict {endereço:
    palavra}) substitui a memória de instruções montada a partir de
    ``program``, para o código ficar em qualquer endereço; a palavra
    também vai à porta da cache de instruções (``i_ic_data``).
    ``flash`` (um dict {endereço: palavra}) é a flash atrás da porta 2.
    ``flash_port_value``, quando dado, é aplicado em ``i_flash_data`` no
    lugar da instrução, para mostrar que a busca não o usa. ``sdram``
    (um dict {endereço: palavra}) liga um escravo para a janela da
    SDRAM; ``sdram_stall(n)`` dá os ciclos de parada do n-ésimo acesso e
    ``sdram_error(endereço)`` faz o acesso a esse endereço terminar com
    ready e erro juntos. O escravo segura ``i_ext_ready`` até o núcleo
    avançar e confirma o dado lido depois disso, como a ponte da placa.
    ``ic_latency(n)`` dá os ciclos de espera do n-ésimo endereço novo
    buscado pela porta da cache de instruções (``i_ic_ready``).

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
        Conteúdo da RAM ao final, como {endereço: palavra}.
    """
    imem, memories, slave = _models(dut, program, options)
    monitor = options.get("monitor")
    ic_latency = options.get("ic_latency")
    ic_wait = None if ic_latency is None else _IcWait(ic_latency)

    await _start(dut, slave is not None)
    for _ in range(max_cycles):
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        memories.present(dut)
        _drive_fetch(
            dut,
            imem,
            options.get("flash_port_value"),
        )
        if ic_wait is not None:
            ic_wait.drive(dut)
        memories.capture(dut)
        if slave is not None:
            await slave.step()
        if monitor is not None:
            monitor(dut)
        if memories.ram.get(DONE_ADDR) == 1:
            break

    check_equal(memories.ram.get(DONE_ADDR), 1, "the program did not finish")
    return memories.ram
