"""Falha de busca da entrada da tabela do Zcmt.

Com as falhas de acesso, jvt aponta para a memória de dados, que não é
executável: cm.jalt gera a causa 1 com mepc na instrução, mtval no
endereço da entrada e ra intacto.

As palavras foram montadas com riscv32-unknown-elf-as
-march=rv32imc_zicsr_zcmt_zcb a partir do endereço 0.
"""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.dut import Dut

PROGRAM = """
    04136421 02971004 82930000 907301a2 63213052 01731073 05a00093 a025a0a2
    34202573 2573c008 05973410 85930000 8d0dff25 2573c048 c4083430 00142623
    2e234f05 a0016fe4
"""
DATA = 0x8100
# mcause, mepc menos o endereço do cm.jalt, mtval (entrada 40 de uma
# tabela em 0x8000) e ra.
EXPECTED = {0: 1, 4: 0, 8: 0x80A0, 12: 0x5A}


@cocotb.test()
async def test_table_fetch_fault(dut: Dut) -> None:
    """Rode o programa e confira a exceção.

    Parameters
    ----------
    dut : Dut
        Núcleo.
    """
    words = [int(word, 16) for word in PROGRAM.split()]
    dmem = await run_program(dut, words, boot_fetch=True)
    for offset, value in EXPECTED.items():
        check_equal(dmem.get(DATA + offset), value, f"valor em {offset}")
