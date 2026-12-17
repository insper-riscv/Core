"""Testes das instruções comprimidas (Zca e Zcb) no núcleo.

Um programa com instruções de 16 e 32 bits intercaladas confere
instruções de 32 bits partidas entre duas palavras, chamadas e saltos
com o endereço de ligação PC + 2, alvos de 2 bytes, as formas do Zcb e
as exceções ecall, c.ebreak e instrução ilegal de 16 bits, cujo mepc
não é múltiplo de 4. O mesmo programa roda na BOOT_MEMORY e numa região
atendida pela cache de instruções, com espera.

As palavras foram montadas com riscv32-unknown-elf-as
-march=rv32imc_zcb a partir do endereço 0; o código só usa endereços
relativos ao PC.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.dut import Dut, signal

# li x8, 0x8100; li sp, 0x8600; mtvec = tratador; laço
# c.add/c.addi/c.bnez; c.jal e c.jalr para a função; lui/addi partidos;
# c.lbu, c.lh, c.mul, c.not e c.zext.b; c.jr para um alvo de 2 bytes;
# ecall, c.ebreak e ilegal; fim. Tratador: conta as exceções em 32(x8),
# guarda o mepc em 64(x8) e avança o mepc pelo tamanho da instrução.
PROGRAM = """
04136421 81371004 01130000 02976001 82930000 907308a2 44953052 95264501
fcf514fd 20adc008 c04c85b2 00000697 06468693 c4109682 57370001 07131234
c4586787 00c40693 86e4829c c81c9fc5 44a2c43a 9ce19cf5 450dc844 00000697
01268693 45258682 00000013 05130001 cc080645 00730001 90020000 25730000
cc483420 67214485 7fc70713 a001c304 00000617 80828606 34102373 342023f3
04855004 2023d004 03090464 936313d5 03090003 34131073 30200073
"""
EXTERNAL = 0x40000000
# lui t0, 0x40000; jalr x0, 0(t0)
JUMP_TO_EXTERNAL = {0: 0x400002B7, 4: 0x00028067}
DATA = 0x8100
# Valores gravados a partir de DATA, sem os que dependem do endereço.
EXPECTED = {
    0: 15,
    12: 0x12345678,
    16: 0x78 * 0x1234,
    20: 0x87,
    24: 103,
    28: 2,
    32: 3,
}
LINK_JAL = 0x28
LINK_JALR = 0x36
ILLEGAL_AT = 0x7C
# Ciclos entre esvaziamentos da cache e maior espera de uma linha.
FLUSH_EVERY = 40
MAX_WAIT = 5


class LineCache:
    """Cache de instruções que guarda linhas de 16 bytes.

    A falha de uma linha a traz em alguns ciclos, mesmo que o núcleo
    peça outros endereços enquanto isso, e de tempos em tempos a cache
    é esvaziada. O modelo do arnês (``ic_latency``) guarda um endereço
    só, e uma instrução partida entre duas palavras precisa das duas.
    """

    def __init__(self) -> None:
        self.lines: set[int] = set()
        self.filling: int | None = None
        self.wait = self.cycle = self.misses = 0

    def drive(self, dut: Dut) -> None:
        """Responda i_ic_ready desta busca.

        Parameters
        ----------
        dut : Dut
            Núcleo.
        """
        self.cycle += 1
        if self.cycle % FLUSH_EVERY == 0:
            self.lines.clear()
        if self.filling is not None:
            if self.wait == 0:
                self.lines.add(self.filling)
                self.filling = None
            else:
                self.wait -= 1
        if int(signal(dut, "o_ic_sel").value) != 1:
            signal(dut, "i_ic_ready").value = 1
            return
        line = int(signal(dut, "o_if_addr").value) >> 4
        if line not in self.lines and self.filling is None:
            self.filling = line
            self.wait = self.misses % MAX_WAIT
            self.misses += 1
        signal(dut, "i_ic_ready").value = int(line in self.lines)


async def run_behind_cache(dut: Dut, words: list[int]) -> dict[int, int]:
    """Rode um programa atrás da cache de instruções, com falhas.

    O programa fica na região externa, e a BOOT_MEMORY só salta a ela.

    Parameters
    ----------
    dut : Dut
        Núcleo.
    words : list[int]
        Palavras do programa.

    Returns
    -------
    dict[int, int]
        Memória de dados ao final.
    """
    imem = dict(JUMP_TO_EXTERNAL)
    imem.update({EXTERNAL + 4 * i: word for i, word in enumerate(words)})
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
    return dmem


def _words() -> list[int]:
    """Devolva as palavras do programa.

    Returns
    -------
    list[int]
        Palavras de 32 bits.
    """
    return [int(word, 16) for word in PROGRAM.split()]


def _check(dmem: dict[int, int], base: int) -> None:
    """Confira os valores que o programa gravou.

    Parameters
    ----------
    dmem : dict[int, int]
        Memória de dados.
    base : int
        Endereço em que o código rodou.
    """
    wanted = {**EXPECTED, 4: base + LINK_JAL, 8: base + LINK_JALR}
    wanted[64] = base + ILLEGAL_AT
    for offset, value in wanted.items():
        check_equal(dmem.get(DATA + offset), value, f"valor em {offset}")


@cocotb.test()
async def test_compressed_in_boot_memory(dut: Dut) -> None:
    """Rode o programa na BOOT_MEMORY, sem espera.

    Parameters
    ----------
    dut : Dut
        Núcleo.
    """
    _check(await run_program(dut, _words(), boot_fetch=True), 0)


@cocotb.test()
async def test_compressed_behind_the_cache(dut: Dut) -> None:
    """Rode o programa atrás da cache de instruções, com falhas.

    Parameters
    ----------
    dut : Dut
        Núcleo.
    """
    _check(await run_behind_cache(dut, _words()), EXTERNAL)
