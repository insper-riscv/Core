"""Testes da FENCE.I.

Código que reescreve a si mesmo na SDRAM só executa a nova instrução
depois de uma FENCE.I.

A cache de instruções é um modelo em Python que copia uma linha de 16
bytes da memória de apoio na primeira busca e serve essa cópia dali em
diante, então um store em código que já está na cache fica invisível
até o núcleo pulsar ic_inval.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.cores.fetch_stall import (
    BOOT,
    CODE_BASE,
    addi,
    jal,
    jalr,
    lui,
    sw,
)
from tests.python.unittests.cores.sdram_stall import (
    DATA_BASE,
    SDRAM_BASE,
    bytes_merge,
)
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import monitor_if_enabled

FENCE_I = 0x0000100F
NOP = 0x00000013
TARGET = 14  # índice da palavra da instrução que é reescrita
NEW_INSTR = addi(9, 0, 2)  # 0x00200493


def program(fence: int) -> list[int]:
    """Monta o programa que reescreve a própria instrução.

    Parameters
    ----------
    fence : int
        Palavra colocada entre a escrita e a segunda execução (FENCE.I
        ou NOP).

    Returns
    -------
    list[int]
        Palavras do programa, a partir de ``CODE_BASE``.
    """
    return [
        lui(1, CODE_BASE >> 12),
        lui(7, DATA_BASE >> 12),
        lui(10, NEW_INSTR >> 12),
        addi(10, 10, NEW_INSTR & 0xFFF),
        jal(5, (TARGET - 4) * 4),  # primeira execução do alvo: x9 = 1
        addi(11, 9, 0),
        sw(10, 1, TARGET * 4),  # reescreve o alvo
        fence,
        jal(5, (TARGET - 8) * 4),  # segunda execução do alvo
        sw(9, 7, 0),
        sw(11, 7, 4),
        addi(12, 0, 1),
        sw(12, 7, 0x7C),
        0x0000006F,
        addi(9, 0, 1),  # TARGET
        jalr(0, 5, 0),
    ]


INPUT_PORTS = (
    "i_boot_memory_data",
    "i_imem_data",
    "i_imem_data2",
    "i_dmem_rdata",
    "i_ic_data",
    "i_ext_rdata",
)
RUN_CYCLES = 3000
DONE_FLAG = 0x807C


class _Model:
    """Cache de instruções, memória de apoio e de dados junto ao núcleo.

    Parameters
    ----------
    fence : int
        Palavra entre a escrita e a segunda execução do alvo.
    latency : int
        Ciclos de espera de um miss da cache de instruções.
    flush_latency : int or None
        Ciclos até ``dc_done`` após um pedido de flush; ``None`` para
        cache de dados sem write-back e negativo para resposta no
        mesmo ciclo.
    """

    def __init__(
        self, fence: int, latency: int, flush_latency: int | None
    ) -> None:
        self.boot = {4 * i: w for i, w in enumerate(BOOT)}
        self.backing = {
            CODE_BASE + 4 * i: w for i, w in enumerate(program(fence))
        }
        self.latency = latency
        self.flush_latency = flush_latency
        self.lines: dict[
            int, list[int]
        ] = {}  # a cache: endereço da linha -> quatro palavras
        self.dirty: dict[
            int, int
        ] = {}  # stores retidos pela cache de dados (write-back)
        self.flush_countdown: int | None = None
        self.flushes = 0
        self.dmem: dict[int, int] = {}
        self.inval_pulses = 0
        self.read_pending = 0
        self.last_addr: int | None = None
        self.pending_line: int | None = None
        self.wait = 0

    def serve_fetch(self, dut: Dut) -> None:
        """Responde a busca de instrução pela cache.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        addr = int(dut.o_if_addr.value) & ~3
        dut.i_dmem_rdata.value = self.read_pending
        word = self.boot.get(addr, 0)
        dut.i_boot_memory_data.value = word
        dut.i_imem_data.value = word
        if int(dut.o_ic_sel.value) != 1:
            self.last_addr = None
            dut.i_ic_ready.value = 1
            return
        line = addr & ~0xF
        if line not in self.lines:
            self._fill(line)
        if line in self.lines:
            dut.i_ic_data.value = self.lines[line][(addr >> 2) & 3]
            dut.i_ic_ready.value = 1
        else:
            dut.i_ic_ready.value = 0

    def _fill(self, line: int) -> None:
        """Conta a latência do miss e depois busca a linha.

        O preenchimento corre por conta própria: continua enquanto o
        núcleo muda o endereço (a busca volta à instrução depois de um
        miss).

        Parameters
        ----------
        line : int
            Endereço da linha pedida.
        """
        if self.pending_line is None:
            self.pending_line = line
            self.wait = self.latency
        if self.wait == 0:
            self.lines[self.pending_line] = [
                self.backing.get(self.pending_line + 4 * k, 0)
                for k in range(4)
            ]
            self.pending_line = None
        else:
            self.wait -= 1

    def _flush_now(self, dut: Dut) -> None:
        """Escreve os stores sujos de volta e avisa o núcleo.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        self.backing.update(self.dirty)
        self.dirty.clear()
        dut.i_dc_done.value = 1

    def serve_flush(self, dut: Dut) -> None:
        """Responde o pedido de flush da cache de dados write-back.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        dut.i_dc_done.value = 0
        if self.flush_latency is None:
            return
        if int(dut.o_dc_flush.value):
            self.flushes += 1
            if self.flush_latency < 0:
                # uma cache de dados que responde no próprio ciclo do
                # pedido
                self._flush_now(dut)
            else:
                self.flush_countdown = self.flush_latency
        elif self.flush_countdown == 0:
            self._flush_now(dut)
            self.flush_countdown = None
        elif self.flush_countdown is not None:
            self.flush_countdown -= 1

    def _store_external(self, dut: Dut) -> None:
        """Aplica o store que a porta externa completa.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        a = int(dut.o_ext_addr.value) & ~3
        if a < SDRAM_BASE:
            # a memória de dados no barramento (config da cache de
            # dados): os resultados do programa ficam no modelo da
            # memória de dados
            target = self.dmem
            base = self.dmem.get(a, 0)
        else:
            target = self.backing if self.flush_latency is None else self.dirty
            base = target.get(a, self.backing.get(a, 0))
        target[a] = bytes_merge(
            base,
            int(dut.o_ext_wdata.value),
            int(dut.o_ext_byteena.value),
        )

    def _access_dmem(self, dut: Dut) -> None:
        """Aplica a leitura e a escrita da memória de dados interna.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        if not int(dut.o_dmem_en.value):
            return
        a = int(dut.o_dmem_addr.value) & ~3
        if int(dut.o_dmem_rden.value):
            self.read_pending = self.dmem.get(a, 0)
        if int(dut.o_dmem_wren.value):
            self.dmem[a] = bytes_merge(
                self.dmem.get(a, 0),
                int(dut.o_dmem_wdata.value),
                int(dut.o_dmem_byteena.value),
            )

    def serve_memory(self, dut: Dut) -> None:
        """Aplica a invalidação, os stores na SDRAM e os dados.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        if int(dut.o_ic_inval.value):
            self.lines.clear()
            self.inval_pulses += 1
        if int(dut.o_ext_wren.value) and int(dut.o_mem_advance.value):
            self._store_external(dut)
        self._access_dmem(dut)


async def run(
    dut: Dut, fence: int, latency: int = 2, flush_latency: int | None = None
) -> tuple[dict[int, int], tuple[int, int]]:
    """Roda o programa e devolve (dados, (pulsos de inval., flushes)).

    Com flush_latency a cache de dados é write-back: um store fica sujo
    na cache e só chega à memória de apoio quando o núcleo pede um flush
    e o modelo responde dc_done flush_latency ciclos depois (valor
    negativo: no próprio ciclo do pedido).

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    fence : int
        Palavra entre a escrita e a segunda execução do alvo.
    latency : int
        Ciclos de espera de um miss da cache de instruções.
    flush_latency : int or None
        Latência do flush, como descrito acima; ``None`` sem
        write-back.

    Returns
    -------
    tuple[dict[int, int], tuple[int, int]]
        Conteúdo da memória de dados e (pulsos de invalidação, flushes).
    """
    model = _Model(fence, latency, flush_latency)

    dut.i_rst.value = 1
    for sig in INPUT_PORTS:
        getattr(dut, sig).value = 0
    dut.i_ic_ready.value = 0
    dut.i_ext_ready.value = 1
    dut.i_dc_done.value = 0
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    finish_rhti = monitor_if_enabled(dut)
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0

    for _ in range(RUN_CYCLES):
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        model.serve_fetch(dut)
        model.serve_flush(dut)
        # a resposta da cache de dados chega ao núcleo
        await Timer(1, unit="ns")
        model.serve_memory(dut)
        if model.dmem.get(DONE_FLAG) == 1:
            break
    finish_rhti()
    return model.dmem, (model.inval_pulses, model.flushes)


@cocotb.test()
async def test_fence_i_makes_the_new_instruction_run(
    dut: Dut,
) -> None:
    """Verifica que a FENCE.I faz a nova instrução executar."""
    dmem, (pulses, _) = await run(dut, FENCE_I)
    check_equal(dmem.get(0x8004), 1, "the first run of the target")
    check_equal(
        dmem.get(0x8000),
        2,
        f"the rewritten instruction did not run: x9 = {dmem.get(0x8000)}",
    )
    check_equal(pulses, 1, f"{pulses} invalidate pulses for one FENCE.I")


@cocotb.test()
async def test_without_fence_i_the_cache_is_stale(
    dut: Dut,
) -> None:
    """Verifica que sem FENCE.I a cache fica velha.

    O modelo pega a falta da fence: um NOP no lugar dela deixa a
    instrução antiga na cache.
    """
    dmem, (pulses, _) = await run(dut, NOP)
    check_equal(dmem.get(0x8000), 1)
    check_equal(pulses, 0)


@cocotb.test()
async def test_fence_i_with_other_latencies(dut: Dut) -> None:
    """Verifica a FENCE.I com outras latências."""
    for lat in (0, 1, 5):
        dmem, _ = await run(dut, FENCE_I, latency=lat)
        check_equal(dmem.get(0x8000), 2, f"latency {lat}")
        check_equal(dmem.get(0x8004), 1, f"latency {lat}")
