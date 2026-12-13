"""Testes de trace_pipe: dados por ID/EX, EX/MEM e MEM/WB."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

# Palavras de instrução e valores distintos, um por dado.
INSN_A, INSN_B = 0x00A58533, 0x00B62023
PC_A, PC_B = 0x100, 0x104
SETTLE_NS = 1


def set_id(dut: Dut, insn: int, pc: int, rs1: int, rs2: int) -> None:
    """Aplica os dados da instrução em ID.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    insn : int
        Palavra da instrução.
    pc : int
        Endereço da instrução.
    rs1 : int
        Índice do primeiro fonte.
    rs2 : int
        Índice do segundo fonte.
    """
    dut.i_id_insn.value = insn
    dut.i_id_pc.value = pc
    dut.i_id_rs1_addr.value = rs1
    dut.i_id_rs2_addr.value = rs2


def set_ex(dut: Dut, base: int) -> None:
    """Aplica dados distintos da instrução em EX, derivados de ``base``.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    base : int
        Valor de partida; cada dado soma um deslocamento próprio.
    """
    dut.i_ex_rs1_data.value = base + 1
    dut.i_ex_rs2_data.value = base + 2
    dut.i_ex_pc_next.value = base + 3
    dut.i_ex_ea.value = base + 4
    dut.i_ex_wdata.value = base + 5
    dut.i_ex_wmask.value = 0x5


def idle(dut: Dut) -> None:
    """Zera os pulsos de controle e o reset.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    """
    for name in ("i_rst", "i_ex_retire", "i_ex_trap", "i_trap_enter"):
        getattr(dut, name).value = 0
    dut.i_mem_trap.value = 0
    dut.i_trap_vector.value = 0


async def reset(dut: Dut) -> None:
    """Liga o clock, habilita os estágios e passa um ciclo em reset.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    """
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    await Timer(SETTLE_NS, unit="ns")
    idle(dut)
    dut.i_idex_en.value = 1
    dut.i_exmem_en.value = 1
    dut.i_rst.value = 1
    set_id(dut, INSN_A, PC_A, 0, 0)
    set_ex(dut, 0)
    await edge(dut)
    dut.i_rst.value = 0


def wb_fields(dut: Dut) -> dict[str, int]:
    """Lê os campos da saída o_wb.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.

    Returns
    -------
    dict[str, int]
        Valor de cada campo da saída.
    """
    wb = dut.o_wb
    names = (
        "insn",
        "pc_rdata",
        "pc_next",
        "rs1_addr",
        "rs2_addr",
        "rs1_rdata",
        "rs2_rdata",
        "mem_addr",
        "mem_wdata",
        "mem_wmask",
        "intr",
    )
    return {name: int(getattr(wb, name).value) for name in names}


async def edge(dut: Dut) -> None:
    """Espera a borda de subida e o assentamento das saídas.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    """
    await RisingEdge(dut.i_clk)
    await Timer(SETTLE_NS, unit="ns")


@cocotb.test()
async def test_three_stage_delay(dut: Dut) -> None:
    """Verifica que o dado chega a o_wb três bordas depois."""
    await reset(dut)
    set_id(dut, INSN_A, PC_A, 11, 12)
    set_ex(dut, 0x1000)
    await edge(dut)
    set_id(dut, INSN_B, PC_B, 13, 14)
    set_ex(dut, 0x2000)
    await edge(dut)
    await edge(dut)
    out = wb_fields(dut)
    check_equal(out["insn"], INSN_A, "insn de A em WB")
    check_equal(out["pc_rdata"], PC_A, "pc de A em WB")
    check_equal(out["rs1_addr"], 11, "rs1_addr de A em WB")
    check_equal(out["rs2_addr"], 12, "rs2_addr de A em WB")
    check_equal(out["rs1_rdata"], 0x2001, "rs1_rdata de A em WB")
    check_equal(out["pc_next"], 0x2003, "pc_next de A em WB")
    check_equal(out["mem_wmask"], 0x5, "mem_wmask de A em WB")


@cocotb.test()
async def test_enables_hold_the_data(dut: Dut) -> None:
    """Verifica que sem habilitação o dado em WB não muda."""
    await reset(dut)
    set_id(dut, INSN_A, PC_A, 1, 2)
    set_ex(dut, 0)
    for _ in range(4):
        await edge(dut)
    before = wb_fields(dut)
    dut.i_idex_en.value = 0
    dut.i_exmem_en.value = 0
    set_id(dut, INSN_B, PC_B, 3, 4)
    set_ex(dut, 0x4000)
    for _ in range(4):
        await edge(dut)
    check_equal(wb_fields(dut), before, "WB mudou sem habilitacao")


@cocotb.test()
async def test_ex_trap_is_one_pulse(dut: Dut) -> None:
    """Verifica o pulso de exceção de EX, um só, com os dados dela.

    O pipeline para com a exceção em MEM e em WB; o pulso só sai quando
    os dados chegam a WB, e uma vez.
    """
    await reset(dut)
    set_id(dut, INSN_A, PC_A, 1, 2)
    await edge(dut)
    set_id(dut, INSN_B, PC_B, 3, 4)
    dut.i_ex_trap.value = 1
    await edge(dut)
    dut.i_ex_trap.value = 0
    dut.i_exmem_en.value = 0
    for _ in range(3):
        await edge(dut)
        check_equal(int(dut.o_trap.value), 0, "pulso com o pipeline parado")
    dut.i_exmem_en.value = 1
    await edge(dut)
    check_equal(int(dut.o_trap.value), 1, "pulso na chegada a WB")
    check_equal(wb_fields(dut)["insn"], INSN_A, "instrução da exceção")
    dut.i_exmem_en.value = 0
    await edge(dut)
    check_equal(int(dut.o_trap.value), 0, "pulso repetido")


@cocotb.test()
async def test_mem_trap_while_stalled(dut: Dut) -> None:
    """Verifica a exceção de MEM com os estágios parados."""
    await reset(dut)
    set_id(dut, INSN_A, PC_A, 1, 2)
    await edge(dut)
    set_id(dut, INSN_B, PC_B, 3, 4)
    await edge(dut)
    dut.i_idex_en.value = 0
    dut.i_exmem_en.value = 0
    dut.i_mem_trap.value = 1
    dut.i_trap_vector.value = 0x400
    await edge(dut)
    dut.i_mem_trap.value = 0
    check_equal(int(dut.o_trap.value), 1, "pulso da exceção de MEM")
    out = wb_fields(dut)
    check_equal(out["insn"], INSN_A, "instrução da exceção")
    check_equal(out["pc_next"], 0x400, "tratador")
    await edge(dut)
    check_equal(int(dut.o_trap.value), 0, "pulso repetido")


@cocotb.test()
async def test_intr_marks_the_first_after_a_trap(dut: Dut) -> None:
    """Verifica que só a primeira instrução depois do trap leva intr."""
    await reset(dut)
    set_id(dut, INSN_A, PC_A, 1, 2)
    dut.i_trap_enter.value = 1
    await edge(dut)
    dut.i_trap_enter.value = 0
    await edge(dut)
    dut.i_ex_retire.value = 1
    seen: list[int] = []
    for _ in range(4):
        await edge(dut)
        seen.append(wb_fields(dut)["intr"])
    # O primeiro 1 é o da bolha que passava por EX, que não é retirada.
    check_equal(seen, [1, 1, 0, 0], "intr por ciclo em WB")
