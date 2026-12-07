"""Testa o banco de CSRs em modo máquina do Zicsr.

csr_file: semântica de leitura/modificação/escrita do Zicsr e banco de
CSRs em modo máquina.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

READ_ONLY_SPACE = 0b11

RW, RS, RC = 0b001, 0b010, 0b011
MSTATUS, MISA, MIE, MTVEC, MSTATUSH = 0x300, 0x301, 0x304, 0x305, 0x310
MSCRATCH, MEPC, MCAUSE, MTVAL, MIP = 0x340, 0x341, 0x342, 0x343, 0x344
MVENDORID, MARCHID, MIMPID, MHARTID, MCONFIGPTR = (
    0xF11,
    0xF12,
    0xF13,
    0xF14,
    0xF15,
)


async def reset(dut: Dut) -> None:
    """Inicia o clock e leva as entradas ao estado de reset.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    """
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_commit.value = 0
    dut.i_addr.value = MSCRATCH
    dut.i_op.value = RS
    dut.i_wdata.value = 0
    dut.i_src_zero.value = 1
    dut.i_trap_take.value = 0
    dut.i_trap_early.value = 0
    dut.i_trap_cause.value = 0
    dut.i_trap_pc.value = 0
    dut.i_trap_tval.value = 0
    dut.i_mret_take.value = 0
    dut.i_rst.value = 1
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)


def _drive(
    dut: Dut, addr: int, op: int, wdata: int, src_zero: int | None
) -> None:
    """Apresenta uma instrução CSR nas entradas."""
    dut.i_addr.value = addr
    dut.i_op.value = op
    dut.i_wdata.value = wdata
    dut.i_src_zero.value = int(wdata == 0) if src_zero is None else src_zero


async def _step(dut: Dut, commit: int) -> tuple[int, int]:
    """Temporiza a instrução apresentada e devolve (antigo, ilegal).

    O par é o que o núcleo mostra antes de a escrita chegar.
    """
    dut.i_commit.value = commit
    await Timer(1, unit="ns")
    seen = int(dut.o_rdata.value), int(dut.o_illegal.value)
    await RisingEdge(dut.i_clk)
    dut.i_commit.value = 0
    await Timer(1, unit="ns")
    return seen


async def access(
    dut: Dut, addr: int, op: int, wdata: int = 0, src_zero: int | None = None
) -> tuple[int, int]:
    """Executa uma instrução CSR, como confirmada.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    addr : int
        Endereço do CSR.
    op : int
        Operação (RW, RS ou RC).
    wdata : int
        Valor de escrita.
    src_zero : int | None
        Indica rs1 = x0; se None, vale 1 quando wdata é zero.

    Returns
    -------
    tuple[int, int]
        Valor antigo lido e indicador de instrução ilegal.
    """
    _drive(dut, addr, op, wdata, src_zero)
    return await _step(dut, 1)


async def access_stalled(
    dut: Dut, addr: int, op: int, wdata: int = 0
) -> tuple[int, int]:
    """Executa uma instrução CSR cujo commit fica em nível baixo.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    addr : int
        Endereço do CSR.
    op : int
        Operação (RW, RS ou RC).
    wdata : int
        Valor de escrita.

    Returns
    -------
    tuple[int, int]
        Valor antigo lido e indicador de instrução ilegal.
    """
    _drive(dut, addr, op, wdata, None)
    return await _step(dut, 0)


async def read(dut: Dut, addr: int) -> int:
    """Lê um CSR sem escrever nele.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    addr : int
        Endereço do CSR.

    Returns
    -------
    int
        Valor lido do CSR.
    """
    return (await access(dut, addr, RS, 0))[0]


@cocotb.test()
async def test_reset_values(dut: Dut) -> None:
    """Verifica reset values."""
    await reset(dut)
    want = {
        MSTATUS: 0x1800,
        MISA: 0x40001100,
        MIE: 0,
        MTVEC: 0,
        MSTATUSH: 0,
        MSCRATCH: 0,
        MEPC: 0,
        MCAUSE: 0,
        MTVAL: 0,
        MIP: 0,
        MVENDORID: 0,
        MARCHID: 0,
        MIMPID: 0,
        MHARTID: 0,
        MCONFIGPTR: 0,
    }
    for addr, value in want.items():
        check_equal(await read(dut, addr), value, f"{addr:#x}")


@cocotb.test()
async def test_csrrw_swaps(dut: Dut) -> None:
    """Verifica que o csrrw troca o valor."""
    await reset(dut)
    check_equal(await access(dut, MSCRATCH, RW, 0xDEADBEEF), (0, 0))
    check_equal(await access(dut, MSCRATCH, RW, 0x12345678), (0xDEADBEEF, 0))
    check_equal(await read(dut, MSCRATCH), 0x12345678)


@cocotb.test()
async def test_csrrs_csrrc_bit_ops(dut: Dut) -> None:
    """Verifica as operações de bit do csrrs e do csrrc."""
    await reset(dut)
    await access(dut, MSCRATCH, RW, 0x0000FF00)
    check_equal((await access(dut, MSCRATCH, RS, 0x000000F0))[0], 0x0000FF00)
    check_equal(await read(dut, MSCRATCH), 0x0000FFF0)
    check_equal((await access(dut, MSCRATCH, RC, 0x00000FF0))[0], 0x0000FFF0)
    check_equal(await read(dut, MSCRATCH), 0x0000F000)


@cocotb.test()
async def test_set_clear_with_zero_source_does_not_write(
    dut: Dut,
) -> None:
    """Verifica que set/clear com fonte zero não escreve.

    CSRRS/CSRRC com rs1 = x0 só leem; um valor zero vindo de um
    registrador também não escreve nada.
    """
    await reset(dut)
    await access(dut, MSCRATCH, RW, 0xA5A5A5A5)
    await access(dut, MSCRATCH, RS, 0, src_zero=1)
    await access(dut, MSCRATCH, RC, 0, src_zero=1)
    check_equal(await read(dut, MSCRATCH), 0xA5A5A5A5)
    # CSRRW com fonte zero escreve zero (RW sempre escreve).
    await access(dut, MSCRATCH, RW, 0, src_zero=1)
    check_equal(await read(dut, MSCRATCH), 0)


@cocotb.test()
async def test_no_commit_no_write(dut: Dut) -> None:
    """Verifica que instrução parada (commit = 0) não altera o CSR."""
    await reset(dut)
    await access_stalled(dut, MSCRATCH, RW, 0x1111)
    check_equal(await read(dut, MSCRATCH), 0)


@cocotb.test()
async def test_field_masks(dut: Dut) -> None:
    """Verifica as máscaras de campo dos CSRs."""
    await reset(dut)
    await access(dut, MSTATUS, RW, 0xFFFFFFFF)
    check_equal(await read(dut, MSTATUS), 0x1888)
    await access(dut, MSTATUS, RW, 0)
    check_equal(await read(dut, MSTATUS), 0x1800)
    await access(dut, MTVEC, RW, 0x80000003)
    check_equal(await read(dut, MTVEC), 0x80000000)
    await access(dut, MEPC, RW, 0x80000003)
    check_equal(await read(dut, MEPC), 0x80000000)
    await access(dut, MCAUSE, RW, 0xFFFFFFFF)
    await access(dut, MTVAL, RW, 0xFFFFFFFF)
    check_equal(await read(dut, MCAUSE), 0xFFFFFFFF)
    check_equal(await read(dut, MTVAL), 0xFFFFFFFF)
    for addr in (MIE, MSTATUSH):
        await access(dut, addr, RW, 0xFFFFFFFF)
        check_equal(await read(dut, addr), 0, f"{addr:#x}")


@cocotb.test()
async def test_read_only_csrs(dut: Dut) -> None:
    """Verifica os CSRs somente leitura.

    Uma escrita efetiva num CSR somente leitura é ilegal e não muda
    nada; uma leitura é válida.
    """
    await reset(dut)
    for addr in (MISA, MIP, MVENDORID, MARCHID, MIMPID, MHARTID, MCONFIGPTR):
        _, illegal = await access(dut, addr, RW, 0xFFFFFFFF)
        want_illegal = int(addr >> 10 == READ_ONLY_SPACE)
        check_equal(illegal, want_illegal, f"{addr:#x} write")
        _, illegal = await access(dut, addr, RS, 0, src_zero=1)
        check_equal(illegal, 0, f"{addr:#x} read")
    check_equal(await read(dut, MISA), 0x40001100)
    check_equal(await read(dut, MIP), 0)


@cocotb.test()
async def test_unknown_csr_is_illegal(dut: Dut) -> None:
    """Verifica que um CSR desconhecido é ilegal."""
    await reset(dut)
    for addr in (
        0x000,
        0x100,
        0x302,
        0x303,
        0x306,
        0x30A,
        0x31A,
        0x320,
        0x7A0,
        0xB00,
        0xC00,
        0xF10,
        0xFFF,
    ):
        check_equal(
            (await access(dut, addr, RS, 0, src_zero=1))[1], 1, f"{addr:#x}"
        )


async def take_trap(dut: Dut, cause: int, pc: int, tval: int) -> None:
    """Toma um trap e espera o ciclo de bolha que o segue.

    mepc, mcause e mtval gravam um ciclo depois do trap, e a instrução
    que entra em EX nesse ciclo é uma bolha: sem commit nem leitura.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    cause : int
        Valor de mcause do trap.
    pc : int
        PC da instrução que causou o trap.
    tval : int
        Valor de mtval do trap.
    """
    dut.i_trap_cause.value = cause
    dut.i_trap_pc.value = pc
    dut.i_trap_tval.value = tval
    dut.i_trap_take.value = 1
    dut.i_trap_early.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_trap_take.value = 0
    dut.i_trap_early.value = 0
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")


async def take_mret(dut: Dut) -> None:
    """Executa um mret e espera o ciclo seguinte.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    """
    dut.i_mret_take.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_mret_take.value = 0
    await Timer(1, unit="ns")


@cocotb.test()
async def test_trap_records_the_exception_and_closes_the_interrupt_enable(
    dut: Dut,
) -> None:
    """Verifica o registro da exceção e o fechamento do enable.

    O trap grava a exceção e fecha o enable de interrupção.
    """
    await reset(dut)
    await access(dut, MTVEC, RW, 0x00000200)
    await access(dut, MSTATUS, RS, 0x8)  # MIE = 1
    check_equal(await read(dut, MSTATUS), 0x1808)
    await take_trap(dut, cause=11, pc=0x00001234, tval=0x77)
    check_equal(await read(dut, MEPC), 0x1234)
    check_equal(await read(dut, MCAUSE), 11)
    check_equal(await read(dut, MTVAL), 0x77)
    check_equal(await read(dut, MSTATUS), 0x1880)
    check_equal(int(dut.o_mtvec.value), 0x200)
    check_equal(int(dut.o_mepc.value), 0x1234)


@cocotb.test()
async def test_mret_restores_the_interrupt_enable(
    dut: Dut,
) -> None:
    """Verifica que o mret restaura o enable de interrupção."""
    await reset(dut)
    await access(dut, MSTATUS, RS, 0x8)
    await take_trap(dut, cause=3, pc=0x40, tval=0)
    await take_mret(dut)
    # MIE = MPIE antigo, MPIE = 1
    check_equal(await read(dut, MSTATUS), 0x1888)
    # trap com MIE limpo: MPIE vira 0, e o MRET leva MIE de volta a 0
    await access(dut, MSTATUS, RC, 0x8)
    await take_trap(dut, cause=2, pc=0x44, tval=0)
    check_equal(await read(dut, MSTATUS), 0x1800)
    await take_mret(dut)
    check_equal(await read(dut, MSTATUS), 0x1880)


@cocotb.test()
async def test_trap_aligns_mepc(dut: Dut) -> None:
    """Verifica que o trap alinha o mepc."""
    await reset(dut)
    await take_trap(dut, cause=0, pc=0x1003, tval=0x1002)
    check_equal(await read(dut, MEPC), 0x1000)
