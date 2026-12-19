"""Testes do modulo.

Com o generic rvfi_trace em true, o núcleo leva os dados de cada
instrução (palavra, pc, índices e valores dos fontes depois do
adiantamento, pc seguinte, endereço efetivo e dado de store) até o
estágio WB, no sinal trace_wb, junto da validade do pipeline
(memwb_valid).
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.dut import Dut

# Soma gravada, máscara de um store de palavra e endereços de teste.
SUM = 42
WORD_MASK = 0xF
MIN_SEEN = 6
ADDI_SUM_PC = 8
STORE_PC = 12
JUMP_PC = 16
JUMP_TARGET = 24
JAL_X0_PLUS_8 = 0x0080006F
FIELDS = (
    "insn",
    "pc_rdata",
    "pc_next",
    "rs1_addr",
    "rs2_addr",
    "rs1_rdata",
    "rs2_rdata",
    "mem_addr",
    "mem_wdata",
    "mem_wmask",
)


def build() -> list[int]:
    """Monta o programa de teste.

    Returns
    -------
    list[int]
        Palavras do programa: aritmética com adiantamento, stores e o
        fim em DONE_ADDR.
    """
    return [
        lui(7, DATA_BASE >> 12),
        addi(5, 0, 21),
        addi(6, 5, 21),
        sw(6, 7, 0),
        JAL_X0_PLUS_8,
        addi(14, 0, 2),
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]


def read_wb(dut: Dut) -> dict[str, int]:
    """Lê todos os campos de trace_wb neste ciclo.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.

    Returns
    -------
    dict[str, int]
        Valor de cada campo, por nome.
    """
    wb = dut.trace_wb
    return {name: int(getattr(wb, name).value) for name in FIELDS}


@cocotb.test()
async def test_data_reaches_wb(dut: Dut) -> None:
    """Verifica os dados de cada instrução quando ela está em WB.

    Cada instrução aparece em WB por um ou mais ciclos (uma parada a
    repete), então o teste guarda os dados do pc e confere que os ciclos
    seguintes do mesmo pc trazem os mesmos dados.
    """
    program = build()
    seen: dict[int, dict[str, int]] = {}

    def monitor(dut: Dut) -> None:
        """Guarda e confere os dados da instrução em WB neste ciclo."""
        if int(dut.memwb_valid.value) != 1:
            return
        data = read_wb(dut)
        pc = data["pc_rdata"]
        check_equal(data["insn"], program[pc // 4], f"insn em {pc:#x}")
        if pc in seen:
            check_equal(data, seen[pc], f"dados mudaram em {pc:#x}")
        seen[pc] = data

    dmem = await run_program(dut, program, max_cycles=400, monitor=monitor)
    check_equal(dmem[DATA_BASE], SUM, "o programa nao rodou")
    check_true(len(seen) >= MIN_SEEN, "instrucoes nao chegaram a WB")

    add = seen[ADDI_SUM_PC]
    check_equal(add["pc_next"], ADDI_SUM_PC + 4, "pc seguinte do addi")
    check_equal(add["rs1_addr"], 5, "rs1 do addi")
    check_equal(add["rs1_rdata"], 21, "rs1 do addi depois do adiantamento")
    check_equal(add["mem_addr"], SUM, "soma do addi no endereco efetivo")

    store = seen[STORE_PC]
    check_equal(store["rs1_addr"], 7, "rs1 do store")
    check_equal(store["rs2_addr"], 6, "rs2 do store")
    check_equal(store["rs1_rdata"], DATA_BASE, "base do store")
    check_equal(store["rs2_rdata"], SUM, "dado do store")
    check_equal(store["mem_addr"], DATA_BASE, "endereco do store")
    check_equal(store["mem_wdata"], SUM, "palavra do store")
    check_equal(store["mem_wmask"], WORD_MASK, "mascara do store")

    check_equal(seen[JUMP_PC]["pc_next"], JUMP_TARGET, "alvo do salto")
    check_true(JUMP_PC + 4 not in seen, "a instrucao pulada chegou a WB")
