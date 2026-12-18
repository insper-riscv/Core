"""Busca da entrada da tabela do Zcmt negada pela PMP.

Uma entrada travada da PMP tira a permissão de execução dos 64 bytes
da tabela a partir do índice 32. cm.jt 0 salta, e cm.jalt 40 gera a
causa 1 com mepc na instrução, mtval no endereço da entrada e ra
intacto.

As palavras foram montadas com riscv32-unknown-elf-as
-march=rv32imc_zicsr_zcmt_zcb a partir do endereço 0.
"""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.dut import Dut

PROGRAM = """
    04136421 02971004 82930000 90730422 03173052 03130000 107306e3 46010173
    a899a002 c0104645 08030393 0023d393 0073e393 3b039073 09800393 3a039073
    05a00093 a80da0a2 34202573 2573c048 05973410 85930000 8d0dff25 2573c408
    05973430 85930000 8d0d01e5 2823c448 4f050014 6fe42e23 0001a001 00000013
    00000024 00000000 00000000 00000000 00000000 00000000 00000000 00000000
    00000000 00000000 00000000 00000000 00000000 00000000 00000000 00000000
    00000000 00000000 00000000 00000000 00000000 00000000 00000000 00000000
    00000000 00000000 00000000 00000000 00000000 00000000 00000000 00000000
    00000000 00000000 00000000 00000000 00000000 00000000 00000000 00000000
    00000000 00000000 00000000 00000000 00000000 00000000 00000000 00000000
"""
DATA = 0x8100
# Marca de cm.jt, mcause, mepc menos o endereço do cm.jalt, mtval menos
# a base da tabela (entrada 40) e ra.
EXPECTED = {0: 0x11, 4: 1, 8: 0, 12: 160, 16: 0x5A}


@cocotb.test()
async def test_table_fetch_denied_by_the_pmp(dut: Dut) -> None:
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
