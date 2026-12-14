"""Testes do módulo ext_flash.

O núcleo com a memória de instruções no barramento, em [0x1000, 0x8000):
a memória de instruções divide a porta externa com a janela acima da
memória de dados, em 0x40000000, que nenhuma região do núcleo cobre.

Loads na memória de instruções e loads e stores na janela passam pela
mesma porta, um load desalinhado entre duas palavras da memória de
instruções ou da janela roda em hardware, e a porta da memória de dados
interna (aqui a área de resultado) segue funcionando para os seus
endereços.
"""

from collections.abc import Callable

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import DONE_ADDR, run_program
from tests.python.unittests.cores.sdram_stall import (
    addi,
    jal_self,
    lui,
    lw,
    sw,
)
from tests.python.unittests.dut import Dut

FLASH_BASE = 0x2000
FLASH_CODE = 0x1000
SDRAM_BASE = 0x40000000
RAM_BASE = 0x8000
W0, W1 = 0x11223344, 0x55667788

PROGRAM = [
    addi(0, 0, 0),  # nop: a primeira palavra após o reset não executa
    lui(1, FLASH_BASE >> 12),  # x1 = base da memória de instruções
    lui(7, RAM_BASE >> 12),  # x7 = base de dmem (área de resultado)
    lui(7, RAM_BASE >> 12),  # x7 = base da memória de dados interna (área de resultado)
    lw(3, 1, 0),  # x3 = imem[0]
    lw(4, 1, 4),  # x4 = imem[4], em sequência na porta externa
    sw(3, 2, 0),  # SDRAM[0] = x3
    sw(4, 2, 4),  # SDRAM[4] = x4
    lw(5, 2, 0),  # x5 = SDRAM[0]
    sw(5, 7, 0),  # dmem[0x8000] = imem[0] pela SDRAM
    lw(6, 1, 1),  # desalinhado entre duas palavras da memória de instruções
    sw(6, 7, 4),  # dmem[0x8004]
    lw(8, 2, 3),  # desalinhado entre duas palavras da SDRAM
    sw(8, 7, 8),  # dmem[0x8008]
    addi(10, 0, 1),
    sw(10, 7, DONE_ADDR - RAM_BASE),
    jal_self(),
]


async def _run(
    dut: Dut, stall_for: Callable[[int], int] | None = None
) -> tuple[dict[int, int], dict[int, int]]:
    external = {FLASH_BASE: W0, FLASH_BASE + 4: W1, SDRAM_BASE + 4: 0xAABBCCDD}
    return await run_program(
        dut, PROGRAM, sdram=external, sdram_stall=stall_for
    ), external


def _check(ram: dict[int, int], external: dict[int, int]) -> None:
    check_equal(ram[0x8000], W0)
    check_equal(ram[0x8004], ((W0 >> 8) | (W1 << 24)) & 0xFFFFFFFF)
    # SDRAM[0] = W0 e SDRAM[4] = W1 foram gravados, então a leitura
    # entre eles é o mesmo par
    check_equal(ram[0x8008], ((W0 >> 24) | (W1 << 8)) & 0xFFFFFFFF)
    check_true(external[SDRAM_BASE] == W0 and external[SDRAM_BASE + 4] == W1)
    check_true(
        external[FLASH_BASE] == W0 and external[FLASH_BASE + 4] == W1,
        "the program did not store to the instruction memory",
    )


@cocotb.test()
async def test_flash_and_the_window_share_the_external_port(
    dut: Dut,
"""Verifica que as instruções e a janela dividem a porta externa."""
    """Verifica que a memória de instruções e a janela dividem a porta externa."""
    _check(*await _run(dut))


@cocotb.test()
async def test_the_same_result_with_stalls(dut: Dut) -> None:
    """Verifica o mesmo resultado com travamentos."""
    _check(*await _run(dut, stall_for=lambda n: (n * 3) % 5))


@cocotb.test()
async def test_code_in_the_flash_is_fetched_through_the_instruction_cache(
    dut: Dut,
"""Verifica a busca de código externo pela cache de instruções.
    """Verifica a busca de código da memória de instruções pela cache de instruções.

    O PC passa da memória de boot para a memória de instruções; a
    palavra vem da porta da cache, não da porta da memória de
    instruções.
    """
    boot = [
        addi(0, 0, 0),
        lui(1, FLASH_CODE >> 12),
        _jalr(0, 1, 0),  # salta para a memória de instruções
    ]
    flash_code = [
        lui(7, RAM_BASE >> 12),
        addi(2, 0, 0x55),
        sw(2, 7, 0),  # dmem[0x8000] = 0x55
        addi(10, 0, 1),
        sw(10, 7, DONE_ADDR - RAM_BASE),
        jal_self(),
    ]
    imem = {4 * i: w for i, w in enumerate(boot)}
    imem.update({FLASH_CODE + 4 * i: w for i, w in enumerate(flash_code)})
    ram = await run_program(dut, [], imem=imem, flash_port_value=0xFFFFFFFF)
    check_equal(ram[0x8000], 0x55)


def _jalr(rd: int, rs1: int, imm: int) -> int:
    return ((imm & 0xFFF) << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x67
