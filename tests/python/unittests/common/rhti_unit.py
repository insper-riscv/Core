"""Testes de rhti_unit: os registros da RHTI montados em WB."""

from typing import Any

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import read

# auipc x1, 0; jalr x1, 12(x1); add x3, x1, x2; csrrs x3, mscratch, x1.
AUIPC = 0x00000097
JALR = 0x00C080E7
ADD = 0x002081B3
CSRRS = 0x3400A1F3
PC = 0x100
OTHER, EXCEPTION, INTERRUPT, CALL = 0, 1, 2, 8
STORE, MULTI_LOAD = 1, 2
CSR_READSET = 5


async def _start(dut: Dut) -> None:
    """Reseta o bloco com o clock rodando e as entradas zeradas."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_rst.value = 1
    for name in ("i_retired", "i_trap", "i_irq", "i_rd_data", "i_time"):
        getattr(dut, name).value = 0
    for _ in range(2):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0


async def _event(dut: Dut, insn: int, **inputs: int) -> None:
    """Põe um evento em WB por um ciclo, até os sinais assentarem."""
    wb = dut.i_wb
    values = {
        "insn": insn,
        "pc_rdata": PC,
        "pc_next": PC + 4,
        "rs1_addr": 1,
        "rs2_addr": 2,
        "rs1_rdata": inputs.get("rs1", 0),
        "rs2_rdata": inputs.get("rs2", 0),
        "mem_addr": inputs.get("addr", 0),
        "mem_wdata": 0,
        "mem_wmask": 0,
        "intr": 0,
        "skip": inputs.get("skip", 0),
        "mode": 3,
        "taken": 0,
        "is_load": inputs.get("load", 0),
        "is_store": inputs.get("store", 0),
        "mem_size": inputs.get("size", 2),
        "result": inputs.get("result", 0),
        "cause": inputs.get("cause", 0),
        "tval": inputs.get("tval", 0),
    }
    await RisingEdge(dut.i_clk)
    for name, value in values.items():
        getattr(wb, name).value = value
    dut.i_retired.value = inputs.get("retired", 1)
    dut.i_trap.value = inputs.get("trap", 0)
    dut.i_irq.value = inputs.get("irq", 0)
    dut.i_rd_data.value = inputs.get("rd", 0)
    await FallingEdge(dut.i_clk)


@cocotb.test()
async def test_sequential_jump(dut: Dut) -> None:
    """Verifica que o sijump só vale logo depois do auipc."""
    await _start(dut)
    await _event(dut, AUIPC)
    await _event(dut, JALR)
    check_equal(read(dut.o_instr, "iretire", "itype", "sijump"), (1, CALL, 1))
    await _event(dut, AUIPC)
    await _event(dut, ADD)
    await _event(dut, JALR)
    check_equal(read(dut.o_instr, "sijump"), (0,), "instrução no meio")
    await _event(dut, AUIPC)
    await _event(dut, ADD, retired=0, irq=1, cause=7)
    check_equal(
        read(dut.o_instr, "iretire", "itype", "cause"),
        (0, INTERRUPT, 7),
        "irq",
    )
    await _event(dut, JALR)
    check_equal(read(dut.o_instr, "sijump"), (0,), "interrupção no meio")


@cocotb.test()
async def test_exception(dut: Dut) -> None:
    """Verifica a exceção, sem retirada nem acesso."""
    await _start(dut)
    await _event(dut, ADD, retired=0, trap=1, cause=5, tval=0x44, load=1)
    check_equal(
        read(
            dut.o_instr, "iretire", "itype", "iaddr", "priv", "cause", "tval"
        ),
        (0, EXCEPTION, PC, 3, 5, 0x44),
    )
    check_equal(read(dut.o_data, "dretire"), (0,), "sem acesso")


@cocotb.test()
async def test_data_accesses(dut: Dut) -> None:
    """Verifica o dado de um store, de um acesso do Zcmp e de um CSR."""
    await _start(dut)
    data: Any = dut.o_data
    await _event(dut, ADD, store=1, size=1, addr=0x42, rs2=0x11223344)
    found = read(data, "dretire", "dtype", "daddr", "dsize", "data")
    check_equal(found, (1, STORE, 0x42, 1, 0x3344), "store de meia palavra")
    # Bits 15:13 em 101 no quadrante 2: cm.popret, um load.
    await _event(dut, 0xBE42, skip=1, load=1, addr=0x80, rd=0x55)
    check_equal(read(dut.o_instr, "iretire", "itype", "iaddr"), (0, OTHER, PC))
    check_equal(int(data.dtype.value), MULTI_LOAD, "load do Zcmp")
    check_equal(int(data.data.value), 0x55, "valor do load")
    await _event(dut, CSRRS, rs1=0x0F, result=0xF0)
    check_equal(int(data.dtype.value), CSR_READSET, "csrrs")
    check_equal(int(data.daddr.value), 0x340, "número do CSR")
    check_equal(int(data.data.value), (0xF0 << 32) | 0x0F, "lido e operando")
