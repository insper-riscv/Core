"""Teste do controle do modo de depuração."""

import cocotb
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zicsr.bank_support import pulse, reset_bank

INPUTS = (
    "i_haltreq",
    "i_resumereq",
    "i_resethaltreq",
    "i_ackhavereset",
    "i_instr_valid",
    "i_dret",
    "i_ebreak",
    "i_ifid_ready",
    "i_ex_leave",
    "i_mem_leave",
    "i_enter",
    "i_exc",
    "i_step",
    "i_step_done",
)
HALTREQ = 0b011
STEP = 0b100
RESETHALT = 0b101


async def _settle(dut: Dut, **inputs: int) -> None:
    """Aplica entradas e espera um ciclo.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    **inputs : int
        Portas e valores.
    """
    for name, value in inputs.items():
        getattr(dut, name).value = value
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")


def _is(dut: Dut, name: str, value: int) -> None:
    """Confere uma saída.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    name : str
        Porta.
    value : int
        Valor esperado.
    """
    check_equal(int(getattr(dut, name).value), value, name)


@cocotb.test()
async def test_halt_resume_and_step(dut: Dut) -> None:
    """Parada por pedido, retomada e passo a passo."""
    await reset_bank(dut, INPUTS)
    _is(dut, "o_running", 1)
    _is(dut, "o_havereset", 1)
    await _settle(dut, i_ackhavereset=1)
    _is(dut, "o_havereset", 0)
    await _settle(dut, i_ackhavereset=0, i_haltreq=1)
    _is(dut, "o_halt", 1)
    _is(dut, "o_cause", HALTREQ)
    await pulse(dut, "i_enter")
    _is(dut, "o_halted", 1)
    _is(dut, "o_running", 0)
    _is(dut, "o_halt", 0)
    await _settle(dut, i_haltreq=0, i_step=1, i_resumereq=1)
    _is(dut, "o_resumeack", 1)
    _is(dut, "o_mode", 0)
    await _settle(dut, i_resumereq=0)
    _is(dut, "o_resumeack", 0)
    _is(dut, "o_irq_block", 1)
    _is(dut, "o_halt", 0)
    _is(dut, "o_halt_first", 0)
    await pulse(dut, "i_step_done")
    _is(dut, "o_halt", 1)
    _is(dut, "o_cause", STEP)
    _is(dut, "o_halt_first", 1)


@cocotb.test()
async def test_halt_out_of_reset(dut: Dut) -> None:
    """A causa de resethaltreq vale só antes da primeira instrução."""
    await reset_bank(dut, INPUTS)
    await _settle(dut, i_resethaltreq=1)
    _is(dut, "o_halt", 1)
    _is(dut, "o_cause", RESETHALT)
    await pulse(dut, "i_step_done")
    _is(dut, "o_halt", 0)


@cocotb.test()
async def test_one_instruction_at_a_time(dut: Dut) -> None:
    """A instrução é aceita, injetada uma vez e reportada no fim."""
    await reset_bank(dut, INPUTS)
    _is(dut, "o_instr_ready", 0)
    await pulse(dut, "i_enter")
    dut.i_instr_valid.value = 1
    await Timer(1, unit="ns")
    _is(dut, "o_instr_ready", 0)
    dut.i_ifid_ready.value = 1
    await Timer(1, unit="ns")
    _is(dut, "o_instr_ready", 1)
    _is(dut, "o_inject", 1)
    await _settle(dut)
    _is(dut, "o_instr_ready", 0)
    _is(dut, "o_inject", 0)
    await _settle(dut, i_instr_valid=0, i_resumereq=1)
    _is(dut, "o_resume", 0)
    await _settle(dut, i_resumereq=0, i_ex_leave=1)
    _is(dut, "o_instr_done", 0)
    await _settle(dut, i_ex_leave=0, i_mem_leave=1)
    _is(dut, "o_instr_done", 1)
    _is(dut, "o_instr_err", 0)
    # Exceção ainda antes de EX.
    await _settle(dut, i_mem_leave=0, i_instr_valid=1)
    await _settle(dut, i_instr_valid=0, i_exc=1, i_ex_leave=1)
    _is(dut, "o_instr_done", 1)
    _is(dut, "o_instr_err", 1)
    # DRET não entra no pipeline e tira o hart do modo de depuração.
    await _settle(dut, i_exc=0, i_ex_leave=0, i_instr_valid=1, i_dret=1)
    _is(dut, "o_instr_done", 1)
    _is(dut, "o_instr_err", 0)
    _is(dut, "o_halted", 0)
