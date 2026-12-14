"""Testes de reg_mem_wb: contrato do MEM/WB e as saídas derivadas."""

import cocotb

from tests.python.unittests.common.stage_register import (
    StageRegister,
    check_stage_register,
    start,
)
from tests.python.unittests.dut import Dut

FIELDS = {
    "valid": 1,
    "alu_out": 32,
    "rd": 5,
    "we_reg": 1,
    "ext_dmem_op": 3,
    "wb_sel": 1,
}

# Limites do mapa de endereços (generics padrão), em bytes.
INSTR_END = 32 * 1024
EXT_BASE = 1048576 * 1024
EXT_DMEM_LW, EXT_DMEM_LH, EXT_DMEM_LHU = 0, 1, 2
LAST_BYTE = 3

# O resultado da ULA é dado: flush e reset não o limpam.
KEEP = {"alu_out": 0xFFFFFFFF}


def is_cross(op: int, address: int) -> bool:
    """Diz se o load cruza a palavra (LW desalinhado, LH no byte 3).

    Parameters
    ----------
    op : int
        Código da operação de load.
    address : int
        Endereço do acesso.

    Returns
    -------
    bool
        Verdadeiro se o load cruza a palavra.
    """
    offset = address & 3
    return (op == EXT_DMEM_LW and offset != 0) or (
        op in (EXT_DMEM_LH, EXT_DMEM_LHU) and offset == LAST_BYTE
    )


def derived(values: dict[str, int]) -> dict[str, int]:
    """Devolve we_ok, a região, o cruzamento e o deslocamento.

    Parameters
    ----------
    values : dict[str, int]
        Valores dos campos do registrador.

    Returns
    -------
    dict[str, int]
        As saídas derivadas esperadas.
    """
    address = values["alu_out"]
    cross = is_cross(values["ext_dmem_op"], address)
    return {
        "we_ok": values["we_reg"] & values["valid"],
        "is_imem": int(address < INSTR_END),
        "is_sdram": int(address >= EXT_BASE),
        "is_cross": int(cross),
        "ext_off": 0 if cross else address & 3,
        "cross_sel": (1 << ((address & 3) - 1)) if cross else 0,
    }


@cocotb.test()
async def test_stage_register(dut: Dut) -> None:
    """Verifica o contrato do registrador MEM/WB."""
    await check_stage_register(StageRegister(dut, FIELDS, derived, KEEP))


@cocotb.test()
async def test_regions(dut: Dut) -> None:
    """Varre as fronteiras das regiões, os loads e os deslocamentos."""
    reg = StageRegister(dut, FIELDS, derived, KEEP)
    await start(reg)
    for base in (0, INSTR_END - 4, INSTR_END, EXT_BASE - 4, EXT_BASE):
        for op in range(5):
            for offset in range(4):
                values = reg.random_inputs()
                values["alu_out"] = base + offset
                values["ext_dmem_op"] = op
                await reg.step(values, (1, 0, 0))
                reg.expect(values, f"{base + offset:#x} op {op}")
