"""Testes do zc_decompressor contra o modelo de referência.

Todas as 49152 palavras de 16 bits são aplicadas, com lixo nos bits
[31:16], com as extensões que o config_pkg da variante liga.
"""

import random

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal
from tests.python.unittests.Zca.zc_reference import Extensions, expand

SEED = 0xC0DE


def _extensions(dut: Dut) -> Extensions:
    """Leia as extensões dos generics com que a entidade foi elaborada.

    Parameters
    ----------
    dut : Dut
        Topo ``zc_decompressor``.

    Returns
    -------
    Extensions
        Extensões ligadas nesta entrada do tests.json.
    """
    values = {
        name: bool(int(signal(dut, f"has_{name}").value))
        for name in ("zcb", "zcmop", "mul", "zbb", "zclsd")
    }
    return Extensions(**values)


@cocotb.test()
async def every_half_word(dut: Dut) -> None:
    """Compare a expansão de toda palavra de 16 bits.

    Parameters
    ----------
    dut : Dut
        Topo ``zc_decompressor``.
    """
    ext = _extensions(dut)
    random.seed(SEED)
    for half in range(1 << 16):
        if half & 3 == 3:
            continue
        word = (random.getrandbits(16) << 16) | half
        signal(dut, "i_instr").value = word
        await Timer(1, unit="ns")
        got = int(signal(dut, "o_instr").value)
        check_equal(got, expand(word, ext), f"expansão de 0x{half:04x}")
        check_equal(
            int(signal(dut, "o_compressed").value), 1, f"marca de 0x{half:04x}"
        )


@cocotb.test()
async def words_pass_through(dut: Dut) -> None:
    """Confira que a instrução de 32 bits passa sem mudança.

    Parameters
    ----------
    dut : Dut
        Topo ``zc_decompressor``.
    """
    random.seed(SEED)
    for _ in range(1000):
        word = random.getrandbits(32) | 3
        signal(dut, "i_instr").value = word
        await Timer(1, unit="ns")
        check_equal(
            int(signal(dut, "o_instr").value), word, "passagem de 32 bits"
        )
        check_equal(
            int(signal(dut, "o_compressed").value), 0, "marca de 32 bits"
        )
