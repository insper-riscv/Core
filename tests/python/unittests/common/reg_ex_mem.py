"""Testes de reg_ex_mem: contrato do EX/MEM e o we_ok derivado."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.common.reg_mem_wb import LAST_BYTE, is_cross
from tests.python.unittests.common.stage_register import (
    StageRegister,
    check_stage_register,
)
from tests.python.unittests.dut import Dut

FIELDS = {
    "valid": 1,
    "pc": 32,
    "funct3": 3,
    "alu_out": 32,
    "store_data": 32,
    "byte_mask": 4,
    "rd": 5,
    "we_reg": 1,
    "we_dmem": 1,
    "re_dmem": 1,
    "en_dmem": 1,
    "ext_dmem_op": 3,
    "wb_sel": 1,
}

# Campos de dados, que flush e reset não limpam.
KEEP = {
    "pc": 0xFFFFFFFF,
    "funct3": 0b111,
    "alu_out": 0xFFFFFFFF,
    "store_data": 0xFFFFFFFF,
    "byte_mask": 0b1111,
}


def derived(values: dict[str, int]) -> dict[str, int]:
    """Devolve we_ok e ld (load com rd diferente de x0).

    Parameters
    ----------
    values : dict[str, int]
        Valores dos campos do registrador, por nome.

    Returns
    -------
    dict[str, int]
        Campos derivados esperados: ``we_ok`` e ``ld``.
    """
    return {
        "we_ok": values["we_reg"] & values["valid"],
        "ld": int(values["re_dmem"] == 1 and values["rd"] != 0),
    }


@cocotb.test()
async def test_stage_register(dut: Dut) -> None:
    """Verifica o contrato do registrador EX/MEM."""
    await check_stage_register(StageRegister(dut, FIELDS, derived, KEEP))


async def classify(dut: Dut, address: int) -> tuple[int, int]:
    """Registra um endereço efetivo e devolve (instruções, sdram).

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    address : int
        Endereço efetivo aplicado em ``i_ea``.

    Returns
    -------
    tuple[int, int]
        Valores de ``o_is_imem`` e ``o_is_sdram`` após a borda.
    """
    dut.i_ea.value = address
    dut.i_en.value = 1
    dut.i_flush.value = 0
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    return int(dut.o_is_imem.value), int(dut.o_is_sdram.value)


@cocotb.test()
async def test_address_class_is_registered(dut: Dut) -> None:
    """Verifica a classificação do endereço registrada em EX/MEM."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_rst.value = 0
    check_equal(await classify(dut, 0x00000010), (1, 0))
    check_equal(await classify(dut, 0x40000010), (0, 1))
    check_equal(await classify(dut, 0x00010000), (0, 0))
    dut.i_flush.value = 1
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    check_equal((int(dut.o_is_imem.value), int(dut.o_is_sdram.value)), (0, 0))


# Máscaras de byte dos stores que cruzam a palavra e modos de load.
MASK_WORD, MASK_HALF_HIGH = 0b1111, 0b1100


def crossing(re: int, we: int, ext_op: int, mask: int, offset: int) -> int:
    """Modelo de referência do cruzamento da palavra.

    Parameters
    ----------
    re : int
        Habilita a leitura da memória de dados.
    we : int
        Habilita a escrita da memória de dados.
    ext_op : int
        Código da operação de load (largura e sinal).
    mask : int
        Máscara de bytes do store.
    offset : int
        Deslocamento do endereço dentro da palavra.

    Returns
    -------
    int
        1 se o acesso cruza a palavra, 0 caso contrário.
    """
    load = re and is_cross(ext_op, offset)
    store = we and (
        (mask == MASK_WORD and offset != 0)
        or (mask == MASK_HALF_HIGH and offset == LAST_BYTE)
    )
    return int(bool(load or store))


async def settle(dut: Dut) -> None:
    """Espera uma borda de clock e o assentamento das saídas.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    """
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")


@cocotb.test()
async def test_crossing_is_decided_in_ex_and_registered(
    dut: Dut,
) -> None:
    """Verifica o cruzamento da palavra registrado junto do EX/MEM."""
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_rst.value = 0
    for re, we in ((1, 0), (0, 1), (0, 0)):
        for ext_op in range(5):
            for mask in (0, 0b0001, 0b0011, MASK_HALF_HIGH, MASK_WORD):
                for offset in range(4):
                    dut.i_re_dmem.value = re
                    dut.i_we_dmem.value = we
                    dut.i_ext_dmem_op.value = ext_op
                    dut.i_byte_mask.value = mask
                    await classify(dut, 0x100 + offset)
                    check_equal(
                        int(dut.o_cross.value),
                        crossing(re, we, ext_op, mask, offset),
                        (re, we, ext_op, mask, offset),
                    )
    dut.i_flush.value = 1
    await settle(dut)
    check_equal(int(dut.o_cross.value), 0, "flush limpa o cruzamento")
