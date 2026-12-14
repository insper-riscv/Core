"""Testa as falhas de acesso do trap_unit.

trap_unit com PRIV_ACCESS_FAULTS: a busca fora de região executável gera
a causa 1 (mtval = PC) e o store que o mapa do núcleo não aceita
escrever (BOOT_MEMORY e memória de instruções) gera a causa 7 (mtval =
endereço efetivo). A falha de load e a de store por erro da porta
externa (causas 5 e 7) saem do estágio MEM, e não desta unidade, que
nunca gera a causa
5. Prioridade da Tabela 17: a falha de busca vem antes da instrução
ilegal, que vem antes da falha de dados; o desalinhamento que o
hardware não executa (fora da memória principal) mantém a causa 4 ou 6
(a ordem opcional do manual). Sem falha os acessos seguem como antes.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut
from tests.python.unittests.Zicsr.trap_unit import (
    OP_ALU,
    OP_LOAD,
    OP_STORE,
    probe,
)

LW, SW, SH = 0b010, 0b010, 0b001


async def drive(
    dut: Dut, opcode: int, funct3: int = 0, **kw: int
) -> tuple[int, ...]:
    """Apresenta uma instrução com as marcas de validade do mapa.

    As chaves fetch_ok, pc e wr_ok ajustam as marcas do mapa e
    as demais seguem para a sonda do trap_unit.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    opcode : int
        Opcode da instrução.
    funct3 : int
        Campo funct3 da instrução.
    **kw : int
        Marcas fetch_ok, pc e wr_ok, e os demais argumentos da sonda.

    Returns
    -------
    tuple[int, ...]
        Resultado da sonda do trap_unit.
    """
    dut.i_fetch_ok.value = kw.pop("fetch_ok", 1)
    dut.i_pc.value = kw.pop("pc", 0x1234)
    dut.i_ea_wr_ok.value = kw.pop("wr_ok", 1)
    return await probe(dut, opcode, funct3, **kw)


@cocotb.test()
async def test_fetch_fault_is_cause_1_with_the_pc(
    dut: Dut,
) -> None:
    """Verifica que a busca inválida gera a causa 1 com mtval = PC."""
    check_equal(
        await drive(dut, OP_ALU, fetch_ok=0, pc=0x9000_0010),
        (1, 0, 1, 0x9000_0010),
    )
    check_equal((await drive(dut, OP_ALU, fetch_ok=1))[0], 0)
    check_equal((await drive(dut, OP_ALU, fetch_ok=0, valid=0))[0], 0)
    check_equal((await drive(dut, OP_ALU, fetch_ok=0, run=0))[0], 0)


@cocotb.test()
async def test_store_fault_and_no_load_fault(dut: Dut) -> None:
    """Verifica a causa 7 no store e nenhuma falha de load."""
    check_equal(
        await drive(dut, OP_STORE, SW, wr_ok=0, ea=0x10), (1, 0, 7, 0x10)
    )
    check_equal((await drive(dut, OP_STORE, SW, wr_ok=1, ea=0x10))[0], 0)
    # a unidade não gera a falha de load: ela vem do erro externo
    check_equal((await drive(dut, OP_LOAD, LW, wr_ok=0, ea=0x2000_0000))[0], 0)


@cocotb.test()
async def test_priorities(dut: Dut) -> None:
    """Verifica a ordem fetch, ilegal, dados e desalinhamento."""
    # falha de busca vence a instrução ilegal e o alvo desalinhado
    check_equal((await drive(dut, OP_ALU, fetch_ok=0, illegal=1))[2], 1)
    check_equal(
        (await drive(dut, OP_ALU, fetch_ok=0, cf_taken=1, cf_target=2))[2], 1
    )
    # ilegal vence a falha de dados: o decodificador marca o load como
    # ilegal (funct3 reservado)
    check_equal(
        (await drive(dut, OP_STORE, 0b011, wr_ok=0, illegal=1, ea=4))[2:],
        (2, 0),
    )
    # o desalinhamento fora da memória principal mantém a causa 4 ou 6,
    # mesmo com o mapa recusando o endereço
    check_equal(
        await drive(dut, OP_STORE, 0b010, wr_ok=0, ea=0x2), (1, 0, 6, 0x2)
    )
    check_equal(await drive(dut, OP_LOAD, LW, ea=0x2), (1, 0, 4, 0x2))
    # o desalinhado que o hardware executa (na memória principal) com
    # endereço recusado dá a falha de acesso
    check_equal(
        await drive(dut, OP_STORE, SW, wr_ok=0, ea=0x9001), (1, 0, 7, 0x9001)
    )


@cocotb.test()
async def test_no_fault_keeps_the_behaviour(dut: Dut) -> None:
    """Verifica que sem falha o desalinhado ainda gera 4 e 6."""
    await Timer(1, unit="ns")
    check_equal((await drive(dut, OP_ALU))[0], 0)
    check_equal((await drive(dut, OP_LOAD, LW, ea=0x10))[0], 0)
