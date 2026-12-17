"""Testes das instruções do Zcmp no núcleo.

Um programa chama funções que usam cm.push com cm.popretz e cm.popret,
e executa cm.mva01s e cm.mvsa01. Cada instrução é uma sequência de
micro-operações: o resultado confere a pilha restaurada, os
registradores s preservados, a0 zerado por cm.popretz e o endereço de
retorno. O programa roda na BOOT_MEMORY e atrás de uma cache de
instruções com falhas.

As palavras foram montadas com riscv32-unknown-elf-as
-march=rv32imc_zcb_zcmp a partir do endereço 0, e os valores esperados
são os que o Spike grava.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.compressed import (
    EXTERNAL,
    JUMP_TO_EXTERNAL,
    MAX_WAIT,
    LineCache,
)
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.dut import Dut

PROGRAM = """
04136421 8fa21004 00008137 60010113 64856405 69050485 69850909 0513098d
289904d0 00afa023 002fa223 008fa423 013fa623 45194595 0aa00a93 0bb00b13
a823aefa aa2300af 454500bf 02200593 ac23aeba ae23015f 00ef016f a02302a0
a22302cf a423022f 4405021f 829362a1 a0237fc2 a0010082 4405b882 05134989
bc820630 0613b8fe 4d9d0550 0000befe
"""
DATA = 0x8100
# Deslocamento do endereço de retorno entre os valores gravados.
RETURN_OFFSET = 40
# Valores gravados a partir de DATA: a0 de cm.popretz, sp, s0 e s3
# restaurados, cm.mva01s, cm.mvsa01, a2 e sp depois de cm.popret, e o ra
# que ele devolve (o endereço depois do jal, 0x5E).
EXPECTED = {
    0: 0,
    4: 0x8600,
    8: 0x1000,
    12: 0x1003,
    16: 0xAA,
    20: 0xBB,
    24: 0x11,
    28: 0x22,
    32: 0x55,
    36: 0x8600,
    40: 0x5E,
}


def _words() -> list[int]:
    """Devolva as palavras do programa.

    Returns
    -------
    list[int]
        Palavras de 32 bits.
    """
    return [int(word, 16) for word in PROGRAM.split()]


def _check(dmem: dict[int, int], base: int) -> None:
    """Confira os valores gravados.

    Parameters
    ----------
    dmem : dict[int, int]
        Memória de dados.
    base : int
        Endereço em que o código rodou.
    """
    for offset, value in EXPECTED.items():
        want = value + base if offset == RETURN_OFFSET else value
        check_equal(dmem.get(DATA + offset), want, f"valor em {offset}")


@cocotb.test()
async def test_zcmp_in_boot_memory(dut: Dut) -> None:
    """Rode o programa na BOOT_MEMORY.

    Parameters
    ----------
    dut : Dut
        Núcleo.
    """
    _check(await run_program(dut, _words(), boot_fetch=True), 0)


@cocotb.test()
async def test_zcmp_behind_the_cache(dut: Dut) -> None:
    """Rode o programa atrás da cache de instruções, com falhas.

    Parameters
    ----------
    dut : Dut
        Núcleo.
    """
    imem = dict(JUMP_TO_EXTERNAL)
    imem.update({EXTERNAL + 4 * i: word for i, word in enumerate(_words())})
    cache = LineCache()
    dmem = await run_program(
        dut,
        [],
        imem=imem,
        monitor=cache.drive,
        boot_fetch=True,
        max_cycles=8000,
    )
    check_true(cache.misses > MAX_WAIT, cache.misses)
    _check(dmem, EXTERNAL)
