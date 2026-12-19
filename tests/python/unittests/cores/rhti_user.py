"""Testes da RHTI no modo usuário com instruções comprimidas.

Um programa entra no modo usuário e passa por um laço, acessos a dados,
chamadas, um retorno, um salto inferível em sequência e um ``ecall``,
quase tudo em 16 bits. O monitor confere cada evento contra o RVFI.
"""

from typing import Any

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.dut import Dut
from tests.python.utils.rhti import RhtiMonitor, read, watch

USER, MACHINE = 0, 3
EXCEPTION, ECALL_FROM_USER = 1, 8
# Endereços do programa: a entrada no modo usuário e o tratador.
USER_CODE, HANDLER = 0x24, 0x5C
# Montado de: mtvec, mepc e mstatus zerado, mret; no modo usuário um
# laço com c.sw e c.lw, c.beqz, c.jal, lui e c.jalr, auipc e jalr, c.j
# e ecall; o tratador grava o fim.
PROGRAM = """
00008437 00000297 05828293 30529073 00000297 01428293 34129073 30001073
30200073 45954501 c008050d 15fd4010 c191fde5 200d0001 000002b7 05828293
03179282 00e70000 000100a3 a0110001 00730001 bff50000 8082952e 00008437
00100293 7e542e23 0000006f
"""


def program() -> list[int]:
    """Dá as palavras do programa.

    Returns
    -------
    list of int
        A partir do endereço 0.
    """
    return [int(word, 16) for word in PROGRAM.split()]


@cocotb.test()
async def test_user_mode_compressed(dut: Dut) -> None:
    """Verifica a RHTI no modo usuário com a Zca."""
    events: list[tuple[int, ...]] = []

    def sample() -> None:
        rhti: Any = dut.o_rhti
        fields = read(
            rhti, "iretire", "itype", "iaddr", "priv", "ilastsize", "cause"
        )
        if fields[0] or fields[1] == EXCEPTION:
            events.append(fields)

    task = watch(dut, sample)
    monitor = RhtiMonitor(dut)
    await run_program(dut, program(), boot_fetch=True, drain=8)
    monitor.stop()
    task.cancel()
    user = [e for e in events if e[3] == USER]
    check_true(bool(user), "nada no modo usuário")
    check_equal(user[0][2], USER_CODE, "primeiro endereço em U")
    sizes = [e[4] for e in user if e[0]]
    check_true(sizes.count(0) > sizes.count(1), f"poucas de 16 bits: {sizes}")
    trap = user[-1]
    check_equal((trap[1], trap[5]), (EXCEPTION, ECALL_FROM_USER), "ecall")
    check_equal(
        [e[3] for e in events if e[2] == HANDLER][:1],
        [MACHINE],
        "tratador em M",
    )
