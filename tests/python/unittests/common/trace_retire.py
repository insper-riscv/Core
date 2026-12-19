"""Testes de trace_retire: o registro montado em WB."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.utils.rvfi import FIELDS

# Palavras: add x3, x1, x2; lw, sw e lh em x1; lui x3; csrrw x3,
# mscratch, x1; csrrwi x3, mscratch, 1.
ADD = 0x002081B3
LW = 0x0000A183
LH = 0x00009183
SW = 0x0020A023
LUI = 0x123451B7
CSRRW = 0x340091F3
CSRRWI = 0x3400D1F3
DATA = 0xAABBCCDD
STORED = 0x11223344
SETTLE_NS = 1


async def record(dut: Dut, insn: int, **inputs: int) -> dict[str, int]:
    """Aplica uma instrução em WB e lê o registro montado.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    insn : int
        Palavra da instrução.
    **inputs : int
        ``addr``, ``wmask``, ``wdata``, ``rd``, ``retired`` e ``trap``.

    Returns
    -------
    dict[str, int]
        Valor de cada campo de o_trace.
    """
    wb = dut.i_wb
    values = {
        "insn": insn,
        "pc_rdata": 0x100,
        "pc_next": 0x104,
        "rs1_addr": 1,
        "rs2_addr": 2,
        "rs1_rdata": 7,
        "rs2_rdata": STORED,
        "mem_addr": inputs.get("addr", 0),
        "mem_wdata": inputs.get("wdata", 0),
        "mem_wmask": inputs.get("wmask", 0),
        "intr": 1,
        "mode": 3,
    }
    for name, value in values.items():
        getattr(wb, name).value = value
    dut.i_retired.value = inputs.get("retired", 1)
    dut.i_trap.value = inputs.get("trap", 0)
    rd = inputs.get("rd", 3)
    dut.i_rd_we.value = int(rd >= 0)
    dut.i_rd_idx.value = max(rd, 0)
    dut.i_rd_data.value = DATA
    await Timer(SETTLE_NS, unit="ns")
    trace = dut.o_trace
    return {name: int(getattr(trace, name).value) for name in FIELDS}


def check_fields(out: dict[str, int], **expected: int) -> None:
    """Confere os campos dados por nome."""
    for name, value in expected.items():
        check_equal(out[name], value, name)


@cocotb.test()
async def test_idle_is_all_zero(dut: Dut) -> None:
    """Verifica TRACE_NONE sem instrução."""
    out = await record(dut, LW, retired=0)
    check_equal(out, dict.fromkeys(FIELDS, 0), "registro sem instrução")


@cocotb.test()
async def test_trap_keeps_only_the_flow(dut: Dut) -> None:
    """Verifica que o trap só traz a instrução e o pc."""
    out = await record(dut, LW, retired=0, trap=1, addr=0x8001)
    kept = {"trap": 1, "insn": LW, "pc_rdata": 0x100, "pc_wdata": 0x104}
    kept |= {"intr": 1, "mode": 3, "ixl": 1}
    check_equal(out, dict.fromkeys(FIELDS, 0) | kept, "registro de trap")


@cocotb.test()
async def test_registers_read_and_written(dut: Dut) -> None:
    """Verifica os fontes por classe e o destino, com x0 sem escrita."""
    out = await record(dut, ADD)
    check_fields(out, valid=1, rs1_addr=1, rs2_addr=2, rs2_rdata=STORED)
    check_fields(out, rd_addr=3, rd_wdata=DATA, mem_addr=0, mem_rmask=0)
    check_fields(await record(dut, ADD, rd=0), rd_addr=0, rd_wdata=0)
    check_fields(await record(dut, ADD, rd=-1), rd_addr=0, rd_wdata=0)
    check_fields(await record(dut, LUI), rs1_addr=0, rs2_addr=0, rs1_rdata=0)
    check_fields(await record(dut, CSRRW), rs1_addr=1, rs2_addr=0)
    check_fields(await record(dut, CSRRWI), rs1_addr=0, rs2_addr=0)


@cocotb.test()
async def test_load_lanes(dut: Dut) -> None:
    """Verifica máscara e dado de load nas quatro posições."""
    cases = (
        (LW, 0x8000, 0xF, DATA),
        (LH, 0x8001, 0x6, 0x00CCDD00),
        (LH, 0x8002, 0xC, 0xCCDD0000),
        (LH, 0x8003, 0x3, 0x0000CCDD),
        (LW, 0x8001, 0xF, DATA),
        (LW, 0x8002, 0xF, DATA),
    )
    for insn, addr, mask, data in cases:
        out = await record(dut, insn, addr=addr)
        check_fields(out, mem_addr=addr, mem_rmask=mask, mem_rdata=data)
        check_fields(out, mem_wmask=0, mem_wdata=0, rs2_addr=0)


@cocotb.test()
async def test_store_lanes(dut: Dut) -> None:
    """Verifica que o store que cabe na palavra usa o dado alinhado."""
    lanes = {"addr": 0x8000, "wmask": 0xF, "wdata": STORED}
    out = await record(dut, SW, rd=-1, **lanes)
    check_fields(out, mem_wmask=0xF, mem_wdata=STORED, mem_rmask=0)
    out = await record(dut, SW, rd=-1, addr=0x8002, wmask=0x0, wdata=0)
    check_fields(out, mem_wmask=0xF, mem_wdata=STORED, mem_addr=0x8002)
