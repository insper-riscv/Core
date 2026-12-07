"""Testa o multiplicador DSP do RV32.

dsp_multiplier_rv32: o produto de 64 bits com sinal de dois operandos
de 32 bits, em 3 ciclos do pulso de início até o done.

As varreduras de operandos e o teste de latência constante são os do
multiplicador de Booth, que tem as mesmas portas e o mesmo contrato;
são importados para que as duas unidades os executem.
"""

import cocotb
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.M.booth_multiplier import (
    MASK,
    check,
    multiply,
    reset,
    test_edge_operands,
    test_latency_is_constant,
    test_random_operands,
)

# Os testes importados são coletados deste módulo pelo cocotb.
SHARED_TESTS = (
    test_edge_operands,
    test_latency_is_constant,
    test_random_operands,
)


@cocotb.test()
async def test_latency_is_three_cycles(dut: Dut) -> None:
    """Verifica que a latência é de três ciclos.

    O done sobe três ciclos após o pulso de início (duas bordas depois
    da que amostra i_start, como o auxiliar as conta).
    """
    await reset(dut)
    for a, b in ((0, 0), (MASK, MASK), (0x80000000, 3), (5, 7)):
        check_equal((await multiply(dut, a, b))[2], 2, f"{a:#x} * {b:#x}")


@cocotb.test()
async def test_abort_cancels_the_product(dut: Dut) -> None:
    """Verifica que o abort cancela o produto.

    Um pulso em i_abort durante o cálculo o interrompe: nenhum done
    segue, e o produto seguinte sai certo.
    """
    await reset(dut)
    dut.i_multiplicand.value = 6
    dut.i_multiplier.value = 7
    dut.i_start.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_start.value = 0
    dut.i_abort.value = 1
    await RisingEdge(dut.i_clk)
    dut.i_abort.value = 0
    for _ in range(10):
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
        check_equal(int(dut.o_done.value), 0, "done after an abort")
    await check(dut, [(3, 5), (MASK, 2)])
