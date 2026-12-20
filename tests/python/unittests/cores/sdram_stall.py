"""Stall do pipeline numa memória de dados de latência variável (SDRAM).

O núcleo executa um programa curto contra modelos em Python da memória
de instruções, da memória de dados interna e de um escravo SDRAM. O
escravo responde após um número escolhido de ciclos de stall, mantém
``ext_ready`` alto até o núcleo avançar (ele sabe disso por
``mem_advance``) e só então efetiva o dado lido, como faz a ponte real.
Toda latência deve dar o mesmo resultado arquitetural.
"""

from collections.abc import Callable

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import (
    Prng,
    check_equal,
    check_true,
    log_info,
)
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import monitor_if_enabled

SDRAM_BASE = 0x40000000
DATA_BASE = 0x00008000
TAKEN_BRANCH_FLAG = 0x800C
DATA_PORTS = (
    "i_ext_rdata",
    "i_boot_memory_data",
    "i_imem_data",
    "i_imem_data2",
    "i_dmem_rdata",
)


# --- um codificador RV32I mínimo: só o que o programa precisa
# ----------------------
def r_type(rd: int, f3: int, rs1: int, rs2: int, f7: int) -> int:
    """Codifica uma instrução OP (registrador-registrador).

    Parameters
    ----------
    rd : int
        Registrador de destino.
    f3 : int
        Campo funct3.
    rs1 : int
        Primeiro registrador de origem.
    rs2 : int
        Segundo registrador de origem.
    f7 : int
        Campo funct7.

    Returns
    -------
    int
        A instrução codificada.
    """
    return (
        (f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | 0x33
    )


def i_type(op: int, rd: int, f3: int, rs1: int, imm: int) -> int:
    """Codifica uma instrução do formato I.

    Parameters
    ----------
    op : int
        Opcode.
    rd : int
        Registrador de destino.
    f3 : int
        Campo funct3.
    rs1 : int
        Registrador de origem.
    imm : int
        Imediato de 12 bits.

    Returns
    -------
    int
        A instrução codificada.
    """
    return ((imm & 0xFFF) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op


def s_type(f3: int, rs1: int, rs2: int, imm: int) -> int:
    """Codifica uma instrução do formato S.

    Parameters
    ----------
    f3 : int
        Campo funct3.
    rs1 : int
        Registrador base.
    rs2 : int
        Registrador com o dado.
    imm : int
        Deslocamento de 12 bits.

    Returns
    -------
    int
        A instrução codificada.
    """
    return (
        (((imm >> 5) & 0x7F) << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (f3 << 12)
        | ((imm & 0x1F) << 7)
        | 0x23
    )


def b_type(f3: int, rs1: int, rs2: int, imm: int) -> int:
    """Codifica uma instrução do formato B.

    Parameters
    ----------
    f3 : int
        Campo funct3.
    rs1 : int
        Primeiro registrador de comparação.
    rs2 : int
        Segundo registrador de comparação.
    imm : int
        Deslocamento do desvio.

    Returns
    -------
    int
        A instrução codificada.
    """
    return (
        (((imm >> 12) & 1) << 31)
        | (((imm >> 5) & 0x3F) << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (f3 << 12)
        | (((imm >> 1) & 0xF) << 8)
        | (((imm >> 11) & 1) << 7)
        | 0x63
    )


def lui(rd: int, imm20: int) -> int:
    """Codifica lui.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    imm20 : int
        Imediato de 20 bits.

    Returns
    -------
    int
        A instrução codificada.
    """
    return (imm20 << 12) | (rd << 7) | 0x37


def addi(rd: int, rs1: int, imm: int) -> int:
    """Codifica addi.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador de origem.
    imm : int
        Imediato de 12 bits.

    Returns
    -------
    int
        A instrução codificada.
    """
    return i_type(0x13, rd, 0, rs1, imm)


def add(rd: int, rs1: int, rs2: int) -> int:
    """Codifica add.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Primeiro registrador de origem.
    rs2 : int
        Segundo registrador de origem.

    Returns
    -------
    int
        A instrução codificada.
    """
    return r_type(rd, 0, rs1, rs2, 0)


def lw(rd: int, rs1: int, imm: int) -> int:
    """Codifica lw.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador base.
    imm : int
        Deslocamento de 12 bits.

    Returns
    -------
    int
        A instrução codificada.
    """
    return i_type(0x03, rd, 2, rs1, imm)


def lbu(rd: int, rs1: int, imm: int) -> int:
    """Codifica lbu.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador base.
    imm : int
        Deslocamento de 12 bits.

    Returns
    -------
    int
        A instrução codificada.
    """
    return i_type(0x03, rd, 4, rs1, imm)


def sw(rs2: int, rs1: int, imm: int) -> int:
    """Codifica sw.

    Parameters
    ----------
    rs2 : int
        Registrador com o dado.
    rs1 : int
        Registrador base.
    imm : int
        Deslocamento de 12 bits.

    Returns
    -------
    int
        A instrução codificada.
    """
    return s_type(2, rs1, rs2, imm)


def sb(rs2: int, rs1: int, imm: int) -> int:
    """Codifica sb.

    Parameters
    ----------
    rs2 : int
        Registrador com o dado.
    rs1 : int
        Registrador base.
    imm : int
        Deslocamento de 12 bits.

    Returns
    -------
    int
        A instrução codificada.
    """
    return s_type(0, rs1, rs2, imm)


def beq(rs1: int, rs2: int, imm: int) -> int:
    """Codifica beq.

    Parameters
    ----------
    rs1 : int
        Primeiro registrador de comparação.
    rs2 : int
        Segundo registrador de comparação.
    imm : int
        Deslocamento do desvio.

    Returns
    -------
    int
        A instrução codificada.
    """
    return b_type(0, rs1, rs2, imm)


def jal_self() -> int:
    """Codifica um jal para si mesmo (laço infinito).

    Returns
    -------
    int
        A instrução codificada.
    """
    return 0x0000006F


PROGRAM = [
    addi(0, 0, 0),  # nop: a primeira palavra após o reset não executa
    lui(1, SDRAM_BASE >> 12),  # x1 = base da SDRAM
    lui(7, DATA_BASE >> 12),  # x7 = base da memória de dados interna
    addi(2, 0, 0x11),
    sw(2, 1, 0),  # SDRAM[0] = 0x11
    addi(3, 0, 0x22),
    sw(3, 1, 4),  # SDRAM[4] = 0x22 (stores seguidos na SDRAM)
    lw(4, 1, 0),  # x4 = 0x11
    lw(5, 1, 4),  # x5 = 0x22 (loads seguidos na SDRAM)
    add(6, 4, 5),  # load-use em x5: x6 = 0x33
    sw(6, 7, 0),  # dmem[0x8000] = 0x33
    sw(4, 7, 4),  # dmem[0x8004] = 0x11
    lw(8, 1, 8),  # x8 = SDRAM[8] (pré-carregada com 0xAA)
    beq(0, 0, 16),  # tomado com o load acima ainda em MEM
    addi(9, 0, 0x7F),  # pulada: nunca pode executar
    addi(9, 9, 0x7F),  # pulada
    addi(9, 9, 0x7F),  # pulada (o PC já passou das duas primeiras
    # quando o desvio está em EX, então um redirecionamento perdido
    # executaria estas em vez de chegar ao alvo)
    addi(9, 9, 1),  # alvo: x9 = 1
    sw(8, 7, 8),  # dmem[0x8008] = 0xAA
    sw(9, 7, 12),  # dmem[0x800C] = 1
    sb(2, 1, 1),  # byte 1 da palavra 0 da SDRAM = 0x11 (byteena)
    lw(10, 1, 0),  # x10 = 0x1111
    sw(10, 7, 16),  # dmem[0x8010] = 0x1111
    lbu(11, 1, 1),  # x11 = 0x11
    sw(11, 7, 20),  # dmem[0x8014] = 0x11
    # x13 = 0xC0000000: a janela de periféricos, mesma porta
    lui(13, 0xC0000),
    sw(2, 13, 0),  # [0xC0000000] = 0x11
    lw(14, 13, 0),  # x14 = 0x11
    sw(14, 7, 24),  # dmem[0x8018] = 0x11
    addi(12, 0, 1),
    sw(12, 7, 0x7C),  # dmem[0x807C] = 1: o programa terminou
    jal_self(),
]

EXPECTED_DMEM = {
    0x8000: 0x33,
    0x8004: 0x11,
    0x8008: 0xAA,
    0x800C: 0x01,
    0x8010: 0x1111,
    0x8014: 0x11,
    0x8018: 0x11,
    0x807C: 0x01,
}
EXPECTED_SDRAM = {0x40000000: 0x1111, 0x40000004: 0x22, 0x40000008: 0xAA}


def bytes_merge(old: int, new: int, byteena: int) -> int:
    """Mescla em ``old`` os bytes de ``new`` habilitados em ``byteena``.

    Parameters
    ----------
    old : int
        Palavra antiga.
    new : int
        Palavra nova.
    byteena : int
        Máscara de bytes habilitados.

    Returns
    -------
    int
        A palavra mesclada.
    """
    out = old
    for i in range(4):
        if (byteena >> i) & 1:
            out = (out & ~(0xFF << (8 * i))) | (new & (0xFF << (8 * i)))
    return out


class SdramSlave:
    """Escravo da janela da SDRAM, como a ponte da placa responde.

    Atende o dicionário de memória, atrasando o acesso n em
    ``stall_for(n)`` ciclos. Um acesso a um endereço para o qual
    ``error_for(address)`` é verdadeiro termina com ready e error
    juntos e deixa a memória intacta, como o interconector responde a
    um endereço que nenhum escravo atende.

    Parameters
    ----------
    dut
        Entidade sob teste.
    memory : dict[int, int]
        Memória da SDRAM, indexada pelo endereço da palavra.
    stall_for : callable
        Recebe o índice do acesso e devolve os ciclos de stall.
    error_for : callable, optional
        Recebe o endereço e diz se o acesso termina em erro.
    """

    def __init__(
        self,
        dut: Dut,
        memory: dict[int, int],
        stall_for: Callable[[int], int] | None,
        error_for: Callable[[int], bool] | None = None,
    ) -> None:
        self.dut = dut
        self.memory = memory
        self.stall_for = stall_for
        self.error_for = error_for
        self.fails = False
        self.state = "idle"
        self.countdown = self.accesses = self.pending_read = 0
        self.held_addr: int | None = None
        self.access: dict[str, int] | None = None
        self.advance_seen = False

    def _accept(self) -> None:
        """Aceita o acesso que acabou de aparecer no barramento."""
        dut = self.dut
        self.access = {
            "addr": int(dut.o_ext_addr.value) & ~3,
            "we": int(dut.o_ext_wren.value),
            "wdata": int(dut.o_ext_wdata.value),
            "be": int(dut.o_ext_byteena.value),
        }
        self.held_addr = int(dut.o_ext_addr.value)
        self.fails = bool(
            self.error_for and self.error_for(int(dut.o_ext_addr.value))
        )
        stall = self.stall_for(self.accesses) if self.stall_for else 0
        self.countdown = stall
        self.accesses += 1
        self.state = "wait"

    def _wait(self, active: int) -> None:
        """Mantém o barramento em stall e depois efetiva o acesso.

        Parameters
        ----------
        active : int
            Indica se o acesso ainda está no barramento.

        Raises
        ------
        AssertionError
            Se a espera começou sem um acesso aceito.
        """
        dut = self.dut
        check_true(active, "the access left the bus before it completed")
        check_equal(
            int(dut.o_ext_addr.value),
            self.held_addr,
            "address moved during the wait",
        )
        check_equal(
            int(dut.o_mem_advance.value),
            0,
            "the memory advanced while not ready",
        )
        if self.countdown:
            self.countdown -= 1
            return
        access = self.access
        if access is None:
            raise AssertionError("the wait began without an accepted access")
        if self.fails:
            dut.i_ext_error.value = 1
        elif access["we"]:
            self.memory[access["addr"]] = bytes_merge(
                self.memory.get(access["addr"], 0),
                access["wdata"],
                access["be"],
            )
        else:
            self.pending_read = self.memory.get(access["addr"], 0)
        dut.i_ext_ready.value = 1
        self.state = "done"

    async def step(self) -> None:
        """Avança o escravo em um ciclo."""
        dut = self.dut
        if self.state == "done" and self.advance_seen:
            dut.i_ext_ready.value = 0
            dut.i_ext_error.value = 0
            dut.i_ext_rdata.value = self.pending_read
            self.state, self.advance_seen = "idle", False
            self.held_addr = None
            await Timer(1, unit="ns")
        active = int(dut.o_ext_rden.value) or int(dut.o_ext_wren.value)
        if self.state == "idle" and active:
            self._accept()
        if self.state == "wait":
            self._wait(active)
        if self.state == "done":
            await Timer(1, unit="ns")
            if int(dut.o_mem_advance.value):
                self.advance_seen = True


def _serve_fetch(dut: Dut, imem: dict[int, int]) -> None:
    """Responde a busca no ciclo do seu endereço.

    Na placa a memória de instruções tem clock 120 graus adiantado em
    relação ao núcleo, então a palavra chega no mesmo ciclo.
    """
    if dut.o_if_addr.value.is_resolvable:
        word = imem.get(int(dut.o_if_addr.value) & ~3, 0)
        dut.i_boot_memory_data.value = word
        dut.i_imem_data.value = word


def _record_store(dut: Dut, dmem: dict[int, int]) -> None:
    """Registra o store que a memória de dados vê neste ciclo."""
    if (
        dut.o_dmem_en.value.is_resolvable
        and int(dut.o_dmem_en.value)
        and int(dut.o_dmem_wren.value)
    ):
        addr = int(dut.o_dmem_addr.value) & ~3
        dmem[addr] = bytes_merge(
            dmem.get(addr, 0),
            int(dut.o_dmem_wdata.value),
            int(dut.o_dmem_byteena.value),
        )


async def _run(
    dut: Dut, stall_for: Callable[[int], int]
) -> tuple[dict[int, int], dict[int, int], int]:
    """Executa o programa; stall_for(n) é o stall do n-ésimo acesso."""
    imem = {4 * i: w for i, w in enumerate(PROGRAM)}
    dmem: dict[int, int] = {}
    sdram = {0x40000008: 0xAA}

    dut.i_rst.value = 1
    dut.i_ext_ready.value = 0
    for port in DATA_PORTS:
        getattr(dut, port).value = 0
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    finish_rhti = monitor_if_enabled(dut)

    slave = SdramSlave(dut, sdram, stall_for)
    for _ in range(4000):
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")  # as saídas deste ciclo assentaram
        _serve_fetch(dut, imem)
        _record_store(dut, dmem)
        await slave.step()
        if dmem.get(0x807C) == 1 and slave.state == "idle":
            break

    finish_rhti()
    return dmem, sdram, slave.accesses


def _check(dmem: dict[int, int], sdram: dict[int, int], accesses: int) -> None:
    for addr, want in EXPECTED_DMEM.items():
        check_equal(
            dmem.get(addr),
            want,
            f"dmem[0x{addr:08X}] = {dmem.get(addr)}, expected 0x{want:X}",
        )
    for addr, want in EXPECTED_SDRAM.items():
        check_equal(
            sdram.get(addr),
            want,
            f"SDRAM[0x{addr:08X}] = {sdram.get(addr)}, expected 0x{want:X}",
        )
    check_true(
        TAKEN_BRANCH_FLAG in dmem,
        "the instruction after the taken branch did not run",
    )
    check_equal(
        dmem[TAKEN_BRANCH_FLAG],
        1,
        "the instruction after the taken branch executed",
    )
    check_equal(accesses, 10, f"{accesses} external accesses, expected 10")


@cocotb.test()
async def test_no_wait(dut: Dut) -> None:
    """Verifica sem espera.

    Zero ciclos de stall: ready sobe no primeiro ciclo de todo acesso.
    """
    _check(*await _run(dut, lambda _n: 0))


@cocotb.test()
async def test_fixed_latencies(dut: Dut) -> None:
    """Verifica o mesmo resultado com 1, 2, 3 e 7 stalls por acesso."""
    for s in (1, 2, 3, 7):
        log_info(f"stall cycles per access = {s}")
        _check(*await _run(dut, lambda _n, s=s: s))


@cocotb.test()
async def test_random_latencies(dut: Dut) -> None:
    """Verifica latências aleatórias.

    O mesmo resultado com stalls aleatórios (0 a 9) por acesso, com
    várias sementes.
    """
    for seed in range(8):
        rng = Prng(seed)
        lat = [rng.randint(0, 9) for _ in range(32)]
        log_info(f"seed {seed}: {lat[:9]}")
        _check(*await _run(dut, lambda n, lat=lat: lat[n]))
