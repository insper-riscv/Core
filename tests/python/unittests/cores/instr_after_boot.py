"""Testes do módulo instr_after_boot.

O núcleo com uma memória de instruções externa logo depois da
BOOT_MEMORY, [0x1000, 0x8000), e a memória de dados interna em 0x8000.

O código na memória de instruções é buscado pela porta da cache de
instruções, um load da região da memória de instruções vai para a porta
externa, e a memória de dados interna segue respondendo na sua própria
base.
"""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.cores.harness import DONE_ADDR, run_program
from tests.python.unittests.cores.sdram_stall import (
    addi,
    jal_self,
    lui,
    lw,
    sw,
)
from tests.python.unittests.dut import Dut

INSTR_BASE = 0x1000
IMEM_DATA = 0x2000
DATA_BASE = 0x8000
WORD = 0xCAFEBABE


def _jalr(rd: int, rs1: int, imm: int):
    return ((imm & 0xFFF) << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x67


BOOT = [
    addi(0, 0, 0),
    lui(1, INSTR_BASE >> 12),  # x1 = 0x1000
    _jalr(0, 1, 0),  # salta para a memória de instruções
]
IMEM_CODE = [
    lui(7, DATA_BASE >> 12),
    addi(2, 0, 0x55),
    sw(2, 7, 0),  # dmem[0x8000] = 0x55, a memória de dados interna
    lui(3, IMEM_DATA >> 12),
    lw(4, 3, 0),  # x4 = imem[0x2000], pela porta externa
    sw(4, 7, 4),  # dmem[0x8004]
    addi(10, 0, 1),
    sw(10, 7, DONE_ADDR - DATA_BASE),
    jal_self(),
]


@cocotb.test()
async def test_instruction_memory_after_the_boot_memory(dut: Dut) -> None:
    """Verifica as instruções externas logo depois da BOOT_MEMORY.

    O código roda a partir de 0x1000, o dado da memória de instruções
    vem da porta externa e a memória de dados em 0x8000 continua
    interna.
    """
    imem = {4 * i: w for i, w in enumerate(BOOT)}
    imem.update({INSTR_BASE + 4 * i: w for i, w in enumerate(IMEM_CODE)})
    dmem = await run_program(
        dut,
        [],
        imem=imem,
        imem_port_value=0xFFFFFFFF,
        sdram={IMEM_DATA: WORD},
    )
    check_equal(dmem[DATA_BASE], 0x55)
    check_equal(dmem[DATA_BASE + 4], WORD)
