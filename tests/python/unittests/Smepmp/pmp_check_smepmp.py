"""Testes do pmp_check com mseccfg: MML e MMWP sorteados."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import Prng, check_equal
from tests.python.unittests.dut import Dut, signal
from tests.python.unittests.Smepmp.reference import (
    R,
    W,
    X,
    grant,
    no_match,
)

ENTRIES = 16
OFF, TOR, NAPOT = 0, 1, 3


def _napot(paddr: int) -> int:
    """Devolva a máscara NAPOT de um pmpaddr.

    Parameters
    ----------
    paddr : int
        Valor de pmpaddr.

    Returns
    -------
    int
        Os uns do fim e o bit seguinte.
    """
    return (paddr ^ (paddr + 1)) & 0xFFFFFFFF


def _drive(dut: Dut, port: str, items: list[int]) -> None:
    """Ponha um item por posição de uma porta que é vetor de vetores.

    Parameters
    ----------
    dut : Dut
        Topo ``pmp_check``.
    port : str
        Nome da porta.
    items : list[int]
        Um valor por entrada, a partir da entrada 0.
    """
    for index, item in enumerate(items):
        signal(dut, port)[index].value = item


def _model(
    word: int,
    entries: list[tuple[int, int]],
    access: tuple[int, int],
    secfg: int,
) -> int:
    """Decida o acesso pela entrada de menor número que casa.

    Parameters
    ----------
    word : int
        Endereço em palavras.
    entries : list[tuple[int, int]]
        pmpcfg e pmpaddr de cada entrada.
    access : tuple[int, int]
        Modo M e bit R, W ou X do tipo de acesso.
    secfg : int
        Bits MML e MMWP.

    Returns
    -------
    int
        1 se o acesso passa.
    """
    floor = 0
    for cfg, paddr in entries:
        mode = (cfg >> 3) & 3
        mask = _napot(paddr) if mode == NAPOT else 0
        napot = mode > TOR and (word | mask) == (paddr | mask)
        if napot or (mode == TOR and floor <= word < paddr):
            return grant(cfg, access[0], access[1], secfg)
        floor = paddr
    return no_match(access[0], access[1], secfg)


@cocotb.test()
async def random_entries_and_mseccfg(dut: Dut) -> None:
    """Compare entradas, endereços e mseccfg sorteados.

    Parameters
    ----------
    dut : Dut
        Topo ``pmp_check``.
    """
    random = Prng(4321)
    for _ in range(4000):
        entries = [
            (random.getrandbits(8) & 0x9F, random.randrange(64))
            for _ in range(ENTRIES)
        ]
        word = random.randrange(64)
        access = (random.randrange(2), (R, W, X)[random.randrange(3)])
        secfg = random.randrange(4)
        signal(dut, "i_addr").value = word * 4 + random.randrange(4)
        _drive(dut, "i_cfg", [c for c, _ in entries])
        _drive(dut, "i_paddr", [a for _, a in entries])
        _drive(dut, "i_napot", [_napot(a) for _, a in entries])
        signal(dut, "i_priv_m").value = access[0]
        signal(dut, "i_read").value = int(access[1] == R)
        signal(dut, "i_write").value = int(access[1] == W)
        signal(dut, "i_exec").value = int(access[1] == X)
        signal(dut, "i_secfg").value = secfg
        await Timer(1, unit="ns")
        check_equal(
            int(signal(dut, "o_allowed").value),
            _model(word, entries, access, secfg),
        )
