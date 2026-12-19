"""Testes do pmp_mml: a tabela inteira do manual, nos dois modos."""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal
from tests.python.unittests.Smepmp.reference import MML, R, W, X, grant


@cocotb.test()
async def every_entry_and_access(dut: Dut) -> None:
    """Compare os 256 campos pmpcfg com os três acessos.

    Parameters
    ----------
    dut : Dut
        Topo ``pmp_mml``.
    """
    for cfg in range(256):
        for priv_m in (0, 1):
            for access in (R, W, X):
                signal(dut, "i_cfg").value = cfg
                signal(dut, "i_priv_m").value = priv_m
                signal(dut, "i_read").value = int(access == R)
                signal(dut, "i_write").value = int(access == W)
                signal(dut, "i_exec").value = int(access == X)
                await Timer(1, unit="ns")
                check_equal(
                    int(signal(dut, "o_allowed").value),
                    grant(cfg, priv_m, access, MML),
                    f"cfg {cfg:02x} m {priv_m} access {access}",
                )
