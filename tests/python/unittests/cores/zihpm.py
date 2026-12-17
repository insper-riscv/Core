"""Testes dos contadores de eventos no núcleo.

Um programa conta seus próprios desvios tomados e paradas de load-use.

O programa seleciona um evento em mhpmevent3 ou mhpmevent4, roda um
laço de tamanho conhecido e lê o contador de volta, de modo que os
eventos do núcleo cheguem ao contador certo com a contagem certa.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import NOP
from tests.python.unittests.cores.misaligned_half import lw
from tests.python.unittests.cores.sdram_stall import (
    addi,
    beq,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.dut import Dut

# 1000 tem 10 bits significativos: 5 ciclos fixos e um por bit.
DIV_STALL = 15

MHPMEVENT3, MHPMEVENT4 = 0x323, 0x324
MHPMCOUNTER3, MHPMCOUNTER4 = 0xB03, 0xB04
HPMCOUNTER3 = 0xC03
MCOUNTINHIBIT = 0x320


def csr(funct3: int, rd: int, rs1: int, addr: int) -> int:
    """Codifica uma instrução CSR.

    Parameters
    ----------
    funct3 : int
        Campo funct3 (operação CSR).
    rd : int
        Registrador de destino.
    rs1 : int
        Registrador fonte (ou imediato).
    addr : int
        Endereço do CSR.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (addr << 20) | (rs1 << 15) | (funct3 << 12) | (rd << 7) | 0x73


def csrrw(rd: int, addr: int, rs1: int) -> int:
    """Codifica a instrução csrrw.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    addr : int
        Endereço do CSR.
    rs1 : int
        Registrador fonte.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return csr(0b001, rd, rs1, addr)


def csrrs(rd: int, addr: int, rs1: int = 0) -> int:
    """Codifica a instrução csrrs.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    addr : int
        Endereço do CSR.
    rs1 : int
        Registrador fonte (máscara de bits a ligar).

    Returns
    -------
    int
        Palavra da instrução.
    """
    return csr(0b010, rd, rs1, addr)


def bne(rs1: int, rs2: int, imm: int) -> int:
    """Codifica a instrução bne.

    Parameters
    ----------
    rs1 : int
        Primeiro registrador fonte.
    rs2 : int
        Segundo registrador fonte.
    imm : int
        Deslocamento do desvio em bytes.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return beq(rs1, rs2, imm) | (1 << 12)


def muldiv(funct3: int, rd: int, rs1: int, rs2: int) -> int:
    """Codifica uma instrução da extensão M.

    Parameters
    ----------
    funct3 : int
        Campo funct3 (operação de M).
    rd : int
        Registrador de destino.
    rs1 : int
        Primeiro registrador fonte.
    rs2 : int
        Segundo registrador fonte.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (
        (1 << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (funct3 << 12)
        | (rd << 7)
        | 0x33
    )


DIV, REM = 0b100, 0b110


def program(event: int, iterations: int, body: list[int]) -> list[int]:
    """Monta o programa que mede um evento.

    Seleciona `event` em mhpmevent3, roda `body` `iterations` vezes e
    grava o contador em dmem[0].

    Parameters
    ----------
    event : int
        Código do evento escrito em mhpmevent3.
    iterations : int
        Número de iterações do laço.
    body : list[int]
        Palavras do corpo do laço.

    Returns
    -------
    list[int]
        Palavras do programa.
    """
    return [
        NOP,
        lui(7, DATA_BASE >> 12),
        addi(5, 0, event),
        csrrw(0, MHPMEVENT3, 5),
        addi(6, 0, iterations),
        *body,
        addi(6, 6, -1),
        bne(6, 0, -(4 * (len(body) + 1))),
        csrrs(8, MHPMCOUNTER3),
        sw(8, 7, 0),
        csrrs(9, HPMCOUNTER3),
        sw(9, 7, 4),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]


@cocotb.test()
async def test_taken_branches_are_counted(dut: Dut) -> None:
    """Verifica que os desvios tomados são contados."""
    dmem = await run_program(dut, program(3, 10, [NOP]), max_cycles=3000)
    # o desvio do laço é tomado nove vezes e cai direto na décima
    check_equal(dmem[DATA_BASE], 9)
    check_equal(
        dmem[DATA_BASE + 4], 9, "the user mirror reads the same counter"
    )


@cocotb.test()
async def test_load_use_stalls_are_counted(dut: Dut) -> None:
    """Verifica que as paradas de load-use são contadas."""
    # um load e o uso do seu resultado
    body = [lw(10, 7, 8), addi(11, 10, 1)]
    dmem = await run_program(dut, program(8, 6, body), max_cycles=3000)
    # o uso espera dois ciclos pelo load: um com o load em EX e outro
    # com ele em MEM
    check_equal(
        dmem[DATA_BASE],
        12,
        f"two stall cycles per iteration, counted {dmem[DATA_BASE]}",
    )


@cocotb.test()
async def test_event_zero_counts_nothing(dut: Dut) -> None:
    """Verifica que o evento zero não conta nada."""
    dmem = await run_program(dut, program(0, 10, [NOP]), max_cycles=3000)
    check_equal(dmem[DATA_BASE], 0)


@cocotb.test()
async def test_mcountinhibit_holds_the_counter(dut: Dut) -> None:
    """Verifica que o mcountinhibit segura o contador."""
    prog = program(3, 10, [NOP])
    # inibe o contador antes do laço: bit 3 do mcountinhibit
    prog[4:4] = [addi(12, 0, 1 << 3), csrrw(0, MCOUNTINHIBIT, 12)]
    dmem = await run_program(dut, prog, max_cycles=3000)
    check_equal(dmem[DATA_BASE], 0)


@cocotb.test()
async def test_fused_pairs_are_counted(dut: Dut) -> None:
    """Verifica que os pares fundidos são contados.

    O evento 9 conta o REM que reaproveita o quociente e o resto do DIV
    anterior.
    """
    prog = program(9, 3, [muldiv(DIV, 12, 10, 11), muldiv(REM, 13, 10, 11)])
    prog[4:4] = [addi(10, 0, 1000), addi(11, 0, 7)]
    dmem = await run_program(dut, prog, max_cycles=6000)
    # o primeiro DIV do laço roda inteiro e o REM é fundido; da segunda
    # iteração em diante o registro guarda o DIV de novo (o REM fundido
    # o deixa como estava), então todo REM é fundido
    check_equal(
        dmem[DATA_BASE],
        3,
        f"one fused operation per iteration, counted {dmem[DATA_BASE]}",
    )


@cocotb.test()
async def test_divider_stall_is_counted(dut: Dut) -> None:
    """Verifica que o evento 1 conta os ciclos de parada da divisão."""
    prog = program(1, 1, [muldiv(DIV, 12, 10, 11)])
    prog[4:4] = [addi(10, 0, 1000), addi(11, 0, 7)]
    dmem = await run_program(dut, prog, max_cycles=3000)
    check_equal(
        dmem[DATA_BASE],
        DIV_STALL,
        f"1000 / 7 stalls for {DIV_STALL} cycles, counted {dmem[DATA_BASE]}",
    )


MCYCLE, MSCRATCH = 0xB00, 0x340
READS = 16


def timing_program(addr: int) -> list[int]:
    """Mede em ciclos READS leituras seguidas do CSR addr.

    Guarda a diferença de mcycle em dmem[0].

    Parameters
    ----------
    addr : int
        Endereço do CSR lido.

    Returns
    -------
    list[int]
        Palavras do programa.
    """
    return [
        NOP,
        lui(7, DATA_BASE >> 12),
        csrrs(10, MCYCLE),
        *[csrrs(11, addr) for _ in range(READS)],
        csrrs(12, MCYCLE),
        *[NOP] * 3,
        sub(13, 12, 10),
        sw(13, 7, 0),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]


def sub(rd: int, rs1: int, rs2: int) -> int:
    """Codifica a instrução sub.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Primeiro registrador fonte.
    rs2 : int
        Segundo registrador fonte.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (0x20 << 25) | (rs2 << 20) | (rs1 << 15) | (rd << 7) | 0x33


def add(rd: int, rs1: int, rs2: int) -> int:
    """Codifica a instrução add.

    Parameters
    ----------
    rd : int
        Registrador de destino.
    rs1 : int
        Primeiro registrador fonte.
    rs2 : int
        Segundo registrador fonte.

    Returns
    -------
    int
        Palavra da instrução.
    """
    return (rs2 << 20) | (rs1 << 15) | (rd << 7) | 0x33


@cocotb.test()
async def test_every_csr_read_costs_one_cycle(dut: Dut) -> None:
    """Verifica que cada leitura de CSR custa um ciclo a mais."""
    reads = timing_program(MSCRATCH)
    plain = [NOP if word == csrrs(11, MSCRATCH) else word for word in reads]
    base = await run_program(dut, plain, max_cycles=3000)
    for addr in (MSCRATCH, MHPMCOUNTER3):
        timed = await run_program(dut, timing_program(addr), max_cycles=3000)
        check_equal(
            timed[DATA_BASE] - base[DATA_BASE],
            READS,
            f"CSR {addr:#x}: base {base[DATA_BASE]}, csr {timed[DATA_BASE]}",
        )


@cocotb.test()
async def test_a_read_right_after_a_write_sees_the_new_value(
    dut: Dut,
) -> None:
    """Verifica a escrita de um contador seguida da leitura e do uso."""
    prog = [
        NOP,
        lui(7, DATA_BASE >> 12),
        addi(5, 0, 0x55),
        csrrw(0, MHPMCOUNTER3, 5),
        csrrs(8, MHPMCOUNTER3),
        add(9, 8, 8),
        addi(5, 0, 0x0F),
        csrrs(10, MHPMCOUNTER3, 5),
        csrrs(11, MHPMCOUNTER3),
        sw(8, 7, 0),
        sw(9, 7, 4),
        sw(10, 7, 8),
        sw(11, 7, 12),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    dmem = await run_program(dut, prog, max_cycles=3000)
    check_equal(dmem[DATA_BASE], 0x55)
    check_equal(dmem[DATA_BASE + 4], 0xAA)
    check_equal(dmem[DATA_BASE + 8], 0x55, "csrrs devolve o valor antigo")
    check_equal(dmem[DATA_BASE + 12], 0x5F, "e escreve o valor OU a mascara")


INSTRET = 0xC02
HIGH_BIT = 0x40000000
# Limite abaixo do qual o instret lido não carrega bits do contador.
INSTRET_LIMIT = 0x1000


@cocotb.test()
async def test_a_counter_read_does_not_leak_into_the_next_csr_read(
    dut: Dut,
) -> None:
    """Verifica que o valor lido do banco não vaza na leitura seguinte.

    A leitura registrada do banco guarda o valor do contador lido; o CSR
    lido logo depois (instret) não pode receber esses bits.
    """
    prog = [
        NOP,
        lui(7, DATA_BASE >> 12),
        lui(5, HIGH_BIT >> 12),
        csrrw(0, MHPMCOUNTER3, 5),
        csrrs(8, MHPMCOUNTER3),
        csrrs(9, INSTRET),
        sw(8, 7, 0),
        sw(9, 7, 4),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    dmem = await run_program(dut, prog, max_cycles=3000)
    check_equal(
        dmem[DATA_BASE], HIGH_BIT, "o contador devolve o valor escrito"
    )
    check_true(
        dmem[DATA_BASE + 4] < INSTRET_LIMIT,
        f"instret sem os bits do contador, leu {dmem[DATA_BASE + 4]:#x}",
    )
