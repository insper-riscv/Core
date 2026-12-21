"""Testes do pmp_check, o verificador de acesso da PMP."""

from typing import Any, cast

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


def _drive(port: object, items: list[int]) -> None:
    """Põe um item por posição de uma porta que é vetor de vetores."""
    cast(Any, port).value = list(reversed(items))


def _hit(word: int, cfg: int, paddr: int, floor: int) -> bool:
    """Diz se a entrada casa com a palavra."""
    mode = (cfg >> 3) & 3
    if mode == TOR:
        return floor <= word < paddr
    mask = _napot(paddr) if mode == NAPOT else 0
    return mode != OFF and (word | mask) == (paddr | mask)


def _grant(cfg: int, priv_m: int, access: int) -> int:
    """Diz se a entrada que casou permite o acesso."""
    unlocked_machine = priv_m and not cfg & L
    return int(bool(unlocked_machine or cfg & access))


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
    floors = [0, *(paddr for _, paddr in entries)]
    for (cfg, paddr), floor in zip(entries, floors, strict=False):
        if _hit(word, cfg, paddr, floor):
            return _grant(cfg, priv_m, access)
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
        dut.i_secfg.value = 0
        dut.i_addr.value = word * 4 + random.randrange(4)
        _drive(dut.i_cfg, [c for c, _ in entries])
        _drive(dut.i_paddr, [a for _, a in entries])
        _drive(dut.i_napot, [_napot(a) for _, a in entries])
        dut.i_priv_m.value = priv_m
        dut.i_read.value = int(access == R)
        dut.i_write.value = int(access == W)
        dut.i_exec.value = int(access == X)
        await Timer(1, unit="ns")
        check_equal(
            int(dut.o_allowed.value), _model(word, entries, priv_m, access)
        )
