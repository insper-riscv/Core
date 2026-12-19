"""Testes do núcleo com endereço físico de 14 bits.

É a variante com ADDR_BITS abaixo de 16.

Os programas acessam endereços acima de ``2**14`` cujos 14 bits baixos
são endereços válidos: o acesso nunca pode alcançar o endereço cortado.
Sem falhas de acesso o load lê zero e o store é descartado; com elas, o
load, o store e a busca geram falha com o endereço inteiro em ``mtval``.

As palavras foram montadas com riscv32-unknown-elf-as -march=rv32i_zicsr
a partir do endereço 0.
"""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.dut import Dut

DATA = 0x1000
DONE = DATA + 0x7FC

PLAIN = """
000012b7 5a500313 0062a023 000053b7 07700e13 01c3a023 fff00e93 0003ae83
01d2a223 0002af03 01e2a423 800013b7 01c3a023 0003ae83 01d2a623 0002af03
01e2a823 00100513 7ea2ae23 0000006f
"""
# Sem falhas, load fora do espaço lê zero e a palavra baixa não muda.
PLAIN_EXPECTED = {0: 0x5A5, 4: 0, 8: 0x5A5, 12: 0, 16: 0x5A5}

FAULTS = """
00001437 000011b7 00000297 06028293 30529073 5a500313 1061a023 000053b7
10038393 07700e13 01c3a023 03300e93 0003ae83 21d1a023 800013b7 10038393
01c3a023 1001ae83 21d1a223 00000497 01048493 000043b7 000380e7 00100513
7ea1ae23 0000006f 34202f73 01e42023 34302ff3 01f42223 00840413 00100f93
01ff1663 34149073 30200073 34102f73 004f0f13 341f1073 30200073
"""
# Causa e mtval do store, load e store acima de 2**14 e da busca
# em 0x4000, seguidos do que os dados guardam: o load que falhou não
# escreve o registrador.
FAULTS_EXPECTED = {
    0x0: 7,
    0x4: 0x5100,
    0x8: 5,
    0xC: 0x5100,
    0x10: 7,
    0x14: 0x80001100,
    0x18: 1,
    0x1C: 0x4000,
    0x20: 0,
    0x100: 0x5A5,
    0x200: 0x33,
    0x204: 0x5A5,
}


async def run_and_check(
    dut: Dut, program: str, expected: dict[int, int]
) -> None:
    """Rode o programa e confira os dados a partir de ``DATA``.

    Parameters
    ----------
    dut : Dut
        Núcleo.
    program : str
        Palavras do programa em hexadecimal.
    expected : dict[int, int]
        {deslocamento a partir de ``DATA``: palavra}.
    """
    words = [int(word, 16) for word in program.split()]
    dmem = await run_program(dut, words, boot_fetch=True, done_addr=DONE)
    for offset, value in expected.items():
        check_equal(dmem.get(DATA + offset, 0), value, f"valor em {offset:x}")


@cocotb.test()
async def test_beyond_the_space_without_faults(dut: Dut) -> None:
    """Sem falhas de acesso o que passa de ADDR_BITS não é alcançado.

    Parameters
    ----------
    dut : Dut
        Núcleo com a variante ``narrow``.
    """
    await run_and_check(dut, PLAIN, PLAIN_EXPECTED)
