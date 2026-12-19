"""Testes do módulo fetch_stall.

Busca de instrução na região da SDRAM, com uma cache de instruções de
latência variável.

O programa fica em 0x40000000; uma curta sequência de palavras de boot
na BOOT_MEMORY salta para lá. Um modelo Python da cache de instruções
responde ic_ready após um número escolhido de ciclos para cada novo
endereço de busca e mantém ic_data/ic_ready enquanto o endereço
permanece. Toda latência deve dar o mesmo resultado arquitetural que
nenhuma espera.
"""

from collections.abc import Callable

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import Prng, check_equal, check_true
from tests.python.unittests.cores.sdram_stall import (
    DATA_BASE,
    SDRAM_BASE,
    add,
    addi,
    b_type,
    beq,
    bytes_merge,
    i_type,
    lui,
    lw,
    sw,
)
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import monitor_if_enabled

CODE_BASE = SDRAM_BASE


def bne(rs1: int, rs2: int, imm: int) -> int:
    """Codifica a instrução bne.

    Parameters
    ----------
    rs1 : int
        Primeiro registrador comparado.
    rs2 : int
        Segundo registrador comparado.
    imm : int
        Deslocamento do desvio, em bytes.

    Returns
    -------
    int
        Palavra de instrução codificada.
    """
    return b_type(1, rs1, rs2, imm)


def jal(rd: int, imm: int) -> int:
    """Codifica a instrução jal.

    Parameters
    ----------
    rd : int
        Registrador que recebe o endereço de retorno.
    imm : int
        Deslocamento do salto, em bytes.

    Returns
    -------
    int
        Palavra de instrução codificada.
    """
    return (
        (((imm >> 20) & 1) << 31)
        | (((imm >> 1) & 0x3FF) << 21)
        | (((imm >> 11) & 1) << 20)
        | (((imm >> 12) & 0xFF) << 12)
        | (rd << 7)
        | 0x6F
    )


def jalr(rd: int, rs1: int, imm: int) -> int:
    """Codifica a instrução jalr.

    Parameters
    ----------
    rd : int
        Registrador que recebe o endereço de retorno.
    rs1 : int
        Registrador base do endereço de destino.
    imm : int
        Deslocamento somado à base, em bytes.

    Returns
    -------
    int
        Palavra de instrução codificada.
    """
    return i_type(0x67, rd, 0, rs1, imm)


BOOT = [
    addi(0, 0, 0),  # a primeira palavra após o reset não é executada
    lui(1, CODE_BASE >> 12),
    jalr(0, 1, 0),  # salta para a SDRAM
]

CODE = [
    addi(2, 0, 5),  # 0x40000000
    addi(3, 0, 0),
    add(3, 3, 2),  # loop: x3 += x2
    addi(2, 2, -1),
    bne(2, 0, -8),  # volta ao add: x3 = 15
    lui(7, DATA_BASE >> 12),
    sw(3, 7, 0),  # dmem[0x8000] = 15
    lw(4, 7, 0),
    addi(5, 4, 1),  # uso após load: x5 = 16
    sw(5, 7, 4),  # dmem[0x8004] = 16
    # pula a próxima instrução; x1 = endereço da seguinte ao jal
    jal(1, 8),
    addi(6, 0, 0x7F),  # pulada
    addi(6, 6, 1),  # x6 = 1
    sw(6, 7, 8),  # dmem[0x8008] = 1
    sw(1, 7, 12),  # dmem[0x800C] = CODE_BASE + 4 * 11
    beq(0, 0, 12),  # tomado, pula duas
    addi(8, 0, 0x7F),  # pulada
    addi(8, 8, 0x7F),  # pulada
    addi(8, 0, 9),  # x8 = 9
    sw(8, 7, 16),  # dmem[0x8010] = 9
    addi(12, 0, 1),
    sw(12, 7, 0x7C),  # dmem[0x807C] = 1: terminou
    0x0000006F,  # jal x0, 0
]

EXPECTED_DMEM = {
    0x8000: 15,
    0x8004: 16,
    0x8008: 1,
    0x800C: CODE_BASE + 4 * 11,
    0x8010: 9,
    0x807C: 1,
}


class Model:
    """Boot memory, busca travada e memória de dados em volta do núcleo.

    Parameters
    ----------
    latency_for : Callable[[int], int]
        Dá o número de ciclos de espera latency_for(n) no n-ésimo
        novo endereço de busca.
    """

    def __init__(self, latency_for: Callable[[int], int]) -> None:
        self.boot = {4 * i: w for i, w in enumerate(BOOT)}
        self.code = {CODE_BASE + 4 * i: w for i, w in enumerate(CODE)}
        self.latency_for = latency_for
        self.dmem: dict[int, int] = {}
        self.read_pending = 0
        self.last_addr: int | None = None
        self.pending: int | None = None
        self.done: int | None = None
        self.wait = 0
        self.fetches = 0
        self.waited_cycles = 0

    def serve_fetch(self, dut: Dut) -> None:
        """Responde à busca, travando a porta da cache de instruções.

        Parameters
        ----------
        dut : Dut
            Instância sob teste.
        """
        addr = int(dut.o_if_addr.value) & ~3
        # a memória de dados tem leitura registrada: a palavra de um
        # load em MEM está lá enquanto ele está em WB
        dut.i_dmem_rdata.value = self.read_pending

        word = self.boot.get(addr, 0)
        dut.i_boot_memory_data.value = word
        dut.i_imem_data.value = word

        if int(dut.o_ic_sel.value) != 1:
            self.last_addr = None
            dut.i_ic_ready.value = 1
            return
        if addr != self.last_addr:
            self.last_addr = addr
            if addr != self.done and self.pending is None:
                self.pending = addr
                self.wait = self.latency_for(self.fetches)
                self.fetches += 1
        dut.i_ic_data.value = self.code.get(addr, 0)
        # a espera de um endereço continua mesmo se o núcleo vai para
        # outro endereço e volta (reexecução de uma busca sem
        # resposta)
        if self.pending is not None:
            if self.wait == 0:
                self.done, self.pending = self.pending, None
            else:
                self.wait -= 1
                self.waited_cycles += 1
        dut.i_ic_ready.value = int(addr == self.done)

    def serve_dmem(self, dut: Dut) -> None:
        """Captura a leitura de dados e registra o store deste ciclo.

        Parameters
        ----------
        dut : Dut
            Instância sob teste.
        """
        if int(dut.o_dmem_en.value) and int(dut.o_dmem_rden.value):
            addr = int(dut.o_dmem_addr.value) & ~3
            self.read_pending = self.dmem.get(addr, 0)
        if int(dut.o_dmem_en.value) and int(dut.o_dmem_wren.value):
            a = int(dut.o_dmem_addr.value) & ~3
            self.dmem[a] = bytes_merge(
                self.dmem.get(a, 0),
                int(dut.o_dmem_wdata.value),
                int(dut.o_dmem_byteena.value),
            )


async def run(
    dut: Dut, latency_for: Callable[[int], int]
) -> tuple[dict[int, int], int, int]:
    """Roda o programa e devolve (dados, buscas, ciclos esperados).

    Parameters
    ----------
    dut : Dut
        Instância sob teste.
    latency_for : Callable[[int], int]
        latency_for(n) dá os ciclos que o n-ésimo novo endereço de
        busca na SDRAM espera.

    Returns
    -------
    tuple[dict[int, int], int, int]
        Conteúdo da memória de dados, número de buscas e ciclos
        esperados.
    """
    model = Model(latency_for)

    dut.i_rst.value = 1
    dut.i_boot_memory_data.value = 0
    dut.i_imem_data.value = 0
    dut.i_imem_data2.value = 0
    dut.i_dmem_rdata.value = 0
    dut.i_ic_data.value = 0
    dut.i_ic_ready.value = 0
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    finish_rhti = monitor_if_enabled(dut)
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0

    for _ in range(6000):
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        model.serve_fetch(dut)
        model.serve_dmem(dut)
        if model.dmem.get(0x807C) == 1:
            break
    finish_rhti()
    return model.dmem, model.fetches, model.waited_cycles


def check(dmem: dict[int, int]) -> None:
    """Confere o conteúdo final da memória de dados com o esperado.

    Parameters
    ----------
    dmem : dict[int, int]
        Conteúdo da memória de dados ao fim do programa.
    """
    for a, want in EXPECTED_DMEM.items():
        check_equal(
            dmem.get(a),
            want,
            f"dmem[{a:#x}]={dmem.get(a)}, expected {want:#x}",
        )


@cocotb.test()
async def test_no_wait(dut: Dut) -> None:
    """Verifica o programa sem nenhuma espera."""
    dmem, _, waited = await run(dut, lambda _n: 0)
    check(dmem)
    check_equal(waited, 0)


@cocotb.test()
async def test_fixed_latencies(dut: Dut) -> None:
    """Verifica latências fixas."""
    cycles: dict[int, int] = {}
    for lat in (1, 2, 3, 7):
        dmem, _fetches, waited = await run(dut, lambda _n, lat=lat: lat)
        check(dmem)
        check_true(waited > 0)
        cycles[lat] = waited
    check_true(cycles[7] > cycles[1])


@cocotb.test()
async def test_random_latencies(dut: Dut) -> None:
    """Verifica latências aleatórias."""
    rng = Prng(20261024)
    for _ in range(6):
        seed = rng.getrandbits(32)
        r = Prng(seed)
        dmem, _, _ = await run(dut, lambda _n, r=r: r.choice([0, 0, 1, 2, 5]))
        check(dmem)
