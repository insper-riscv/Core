"""Testes do pmp_check, o verificador de acesso da PMP."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import Prng, check_equal
from tests.python.unittests.dut import Dut

ENTRIES = 16
OFF, TOR, NA4, NAPOT = range(4)
R, W, X, L = 1, 2, 4, 0x80


def _napot(paddr: int) -> int:
    """Máscara NAPOT de um pmpaddr: os uns do fim e o bit seguinte."""
    return (paddr ^ (paddr + 1)) & 0xFFFFFFFF


def _model(
    word: int, entries: list[tuple[int, int]], priv_m: int, access: int
) -> int:
    """Decide o acesso pela entrada de menor número que casa.

    Parameters
    ----------
    word : int
        Endereço em palavras.
    entries : list of (int, int)
        pmpcfg e pmpaddr de cada entrada.
    priv_m : int
        Acesso do modo M.
    access : int
        Bit R, W ou X do tipo de acesso.

    Returns
    -------
    int
        1 se o acesso passa.
    """
    floor = 0
    for cfg, paddr in entries:
        mode = (cfg >> 3) & 3
        mask = _napot(paddr) if mode == NAPOT else 0
        if mode == TOR:
            hit = floor <= word < paddr
        else:
            hit = mode != OFF and (word | mask) == (paddr | mask)
        floor = paddr
        if hit:
            return int(bool((priv_m and not cfg & L) or cfg & access))
    return priv_m


@cocotb.test()
async def test_random_entries_match_the_model(dut: Dut) -> None:
    """Compara com a referência em entradas e endereços sorteados."""
    random = Prng(1234)
    for _ in range(3000):
        entries = [
            (random.getrandbits(8) & 0x9F, random.randrange(64))
            for _ in range(ENTRIES)
        ]
        word = random.randrange(64)
        priv_m = random.randrange(2)
        access = (R, W, X)[random.randrange(3)]
        dut.i_addr.value = word * 4 + random.randrange(4)
        dut.i_cfg.value = [c for c, _ in reversed(entries)]
        dut.i_paddr.value = [a for _, a in reversed(entries)]
        dut.i_napot.value = [_napot(a) for _, a in reversed(entries)]
        dut.i_priv_m.value = priv_m
        dut.i_read.value = int(access == R)
        dut.i_write.value = int(access == W)
        dut.i_exec.value = int(access == X)
        await Timer(1, unit="ns")
        check_equal(
            int(dut.o_allowed.value), _model(word, entries, priv_m, access)
        )
