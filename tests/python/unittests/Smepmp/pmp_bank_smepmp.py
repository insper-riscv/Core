"""Testes do csr_pmp_bank com a Smepmp: o que MML e RLB mudam."""

import cocotb

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut, signal
from tests.python.unittests.Smepmp.reference import (
    MML,
    MMWP,
    RLB,
    TABLE,
    L,
    R,
    W,
    X,
    lrwx,
)
from tests.python.unittests.Zicsr.bank_support import reset_bank, write_csr

PMPCFG0, PMPADDR0, MSECCFG = 0x3A0, 0x3B0, 0x747
PORTS = ("i_addr", "i_wdata", "i_we")
NA4 = 0x10
# Regras travadas que dariam execução: só do modo M ou compartilhadas.
REFUSED = ("1001", "1010", "1011", "1101")


@cocotb.test()
async def shared_regions_need_mml(dut: Dut) -> None:
    """RW = 01 só é guardado com MML.

    Parameters
    ----------
    dut : Dut
        Topo ``csr_pmp_bank``.
    """
    await reset_bank(dut, PORTS)
    check_equal(await write_csr(dut, PMPCFG0, NA4 | W), NA4)
    await write_csr(dut, MSECCFG, MML)
    check_equal(await write_csr(dut, PMPCFG0, NA4 | W), NA4 | W)


@cocotb.test()
async def mml_refuses_executable_locked_rules(dut: Dut) -> None:
    """Cada campo com L ou W é aceito ou ignorado como diz o manual.

    Parameters
    ----------
    dut : Dut
        Topo ``csr_pmp_bank``.
    """
    for bits in TABLE:
        await reset_bank(dut, PORTS)
        cfg = NA4 | sum(
            bit
            for bit, on in zip((L, R, W, X), bits, strict=True)
            if on == "1"
        )
        await write_csr(dut, MSECCFG, MML)
        want = 0 if bits in REFUSED else cfg
        check_equal(
            await write_csr(dut, PMPCFG0, cfg), want, f"LRWX {lrwx(cfg)}"
        )
        # RLB suspende a recusa
        await reset_bank(dut, PORTS)
        await write_csr(dut, MSECCFG, MML | RLB)
        check_equal(await write_csr(dut, PMPCFG0, cfg), cfg, f"RLB {bits}")


@cocotb.test()
async def rlb_unlocks_entries(dut: Dut) -> None:
    """RLB deixa mudar uma entrada travada e o pmpaddr dela.

    Parameters
    ----------
    dut : Dut
        Topo ``csr_pmp_bank``.
    """
    await reset_bank(dut, PORTS)
    check_equal(int(signal(dut, "o_locked").value), 0)
    await write_csr(dut, MSECCFG, RLB)
    await write_csr(dut, PMPADDR0, 0x100)
    await write_csr(dut, PMPCFG0, L | NA4 | R)
    check_equal(await write_csr(dut, PMPADDR0, 0x200), 0x200)
    check_equal(await write_csr(dut, PMPCFG0, NA4 | R), NA4 | R)


@cocotb.test()
async def mseccfg_makes_machine_mode_checked(dut: Dut) -> None:
    """MMWP ou MML ligam a conferência do modo M sem entrada travada.

    Parameters
    ----------
    dut : Dut
        Topo ``csr_pmp_bank``.
    """
    for bit in (MML, MMWP):
        await reset_bank(dut, PORTS)
        check_equal(int(signal(dut, "o_locked").value), 0)
        check_equal(await write_csr(dut, MSECCFG, bit), bit)
        check_equal(int(signal(dut, "o_locked").value), 1)
        check_equal(int(signal(dut, "o_secfg").value), bit)
