"""Testes de stage_mem com endereço físico de 14 bits.

A variante narrow do config_pkg tem a memória de dados de 0x1000 até o
topo do espaço e não tem falhas de acesso. Um endereço acima de 14 bits
não emite acesso, para não alcançar o endereço cortado.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

# Endereços cortados em 14 bits: a memória de dados, a de instruções e a
# BOOT_MEMORY.
INSIDE = (0x1000, 0x0400, 0x0000)
# Bits acima dos 14 do espaço, somados a cada endereço.
ABOVE = (0x4000, 0x40000000, 0xFFFFC000)
FUNCT3_LW = 0b010
ENABLES = (
    "imem_rden2",
    "dmem_en",
    "dmem_wren",
    "dmem_rden",
    "ext_rden",
    "ext_wren",
    "ext_wait",
)


async def access(dut: Dut, address: int, write: int) -> None:
    """Aplica um load ou um store de palavra em MEM.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    address : int
        Endereço do acesso.
    write : int
        1 para store e 0 para load.
    """
    values = {
        "valid": 1,
        "alu_out": address,
        "ea": address,
        "funct3": FUNCT3_LW,
        "store_data": 0xCAFEBABE,
        "byte_mask": 0b1111,
        "we_dmem": write,
        "re_dmem": 1 - write,
        "en_dmem": 1,
        "ext_ready": 0,
    }
    for name, value in values.items():
        getattr(dut, f"i_{name}").value = value
    await Timer(1, unit="ns")


@cocotb.test()
async def test_access_in_the_space_reaches_the_data_memory(dut: Dut) -> None:
    """Cheque o load e o store dentro dos 14 bits."""
    for write in (0, 1):
        await access(dut, 0x1000, write)
        check_equal(int(dut.o_dmem_en.value), 1)
        check_equal(int(dut.o_trap_take.value), 0)


async def check_silent(dut: Dut) -> None:
    """Cheque que nenhuma memória nem a porta externa foi habilitada.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste, com o acesso já aplicado.
    """
    await Timer(1, unit="ns")
    for name in ENABLES:
        check_equal(int(getattr(dut, f"o_{name}").value), 0, name)


@cocotb.test()
async def test_access_above_the_space_reaches_nothing(dut: Dut) -> None:
    """Cheque que nenhum acesso acima de 14 bits é emitido."""
    for above in ABOVE:
        for start in INSIDE:
            for write in (0, 1):
                await access(dut, above | start, write)
                await check_silent(dut)
                check_equal(int(dut.o_trap_take.value), 0)
