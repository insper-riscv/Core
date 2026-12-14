"""Testes de stage_if: busca de instrução e escolha do próximo PC.

O PC é carregado por redirecionamento (trap, MRET, FENCE.I), JALR ou
desvio, nessa prioridade, ou avança de 4 em 4; o endereço escolhe a
fonte da instrução (BOOT_MEMORY, memória de instruções ou I-cache da
região SDRAM) e a falta da I-cache faz o PC voltar à instrução que ficou
sem resposta.
"""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

BOOT, FLASH, SDRAM = 0x0, 0x2000, 0x40000000
IDLE = {
    "hdu_pc_we": 0,
    "pipe_run": 1,
    "ex_branch_taken": 0,
    "ex_jalr_taken": 0,
    "trap_take": 0,
    "mret_take": 0,
    "fencei_take": 0,
    "ic_inval": 0,
    "branch_target": 0x1111,
    "jalr_target": 0x2222,
    "redirect_pc": 0x3333,
    "boot_memory_data": 0xB0B0B0B0,
    "flash_data": 0xF1A5F1A5,
    "ic_data": 0x1CAC4E00,
    "ic_ready": 1,
    "ifid_en": 1,
    "flush_if_id": 0,
    "ifid_pc": 0,
}


async def start(dut: Dut) -> None:
    """Liga o clock e aplica reset, deixando o PC em zero.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    """
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    await apply(dut, {"rst": 1})
    await RisingEdge(dut.i_clk)
    await apply(dut, {})


async def apply(dut: Dut, values: dict[str, int]) -> None:
    """Aplica as entradas (sobre IDLE) e espera a propagação.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    values : dict[str, int]
        Entradas que substituem as de IDLE, sem o prefixo i_.
    """
    dut.i_rst.value = 0
    for name, value in (IDLE | values).items():
        getattr(dut, f"i_{name}").value = value
    await Timer(1, unit="ns")


async def step(dut: Dut, values: dict[str, int]) -> int:
    """Aplica as entradas, avança uma borda e devolve o PC novo.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    values : dict[str, int]
        Entradas que substituem as de IDLE, sem o prefixo i_.

    Returns
    -------
    int
        Valor de o_pc depois da borda.
    """
    await apply(dut, values)
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")
    return int(dut.o_pc.value)


async def goto(dut: Dut, address: int) -> None:
    """Leva o PC a um endereço por redirecionamento.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    address : int
        Endereço de destino do PC.
    """
    pc = await step(dut, {"trap_take": 1, "redirect_pc": address})
    check_equal(pc, address, "redirecionamento")


@cocotb.test()
async def test_sequential_and_stall(dut: Dut) -> None:
    """Verifica que o PC avança com a HDU liberada e congela sem ela."""
    await start(dut)
    check_equal(int(dut.o_pc.value), 0, "PC no reset")
    check_equal(int(dut.o_pc4.value), 4, "PC + 4")
    for index in range(1, 4):
        check_equal(await step(dut, {"hdu_pc_we": 1}), 4 * index, index)
    for _ in range(3):
        check_equal(await step(dut, {}), 12, "stall")
    check_equal(int(dut.o_if_addr.value), 12, "endereço de busca")
    check_equal(int(dut.o_if_rden.value), 1, "leitura sempre habilitada")


@cocotb.test()
async def test_next_pc_priority(dut: Dut) -> None:
    """Verifica a prioridade: redirecionamento, JALR e desvio."""
    await start(dut)
    sources = (
        ({"ex_branch_taken": 1}, 0x1111),
        ({"ex_branch_taken": 1, "ex_jalr_taken": 1}, 0x2222),
        ({"ex_jalr_taken": 1, "mret_take": 1}, 0x3333),
        ({"ex_branch_taken": 1, "fencei_take": 1}, 0x3333),
        ({"ex_branch_taken": 1, "trap_take": 1}, 0x3333),
    )
    for values, target in sources:
        check_equal(await step(dut, values), target, values)


@cocotb.test()
async def test_branch_needs_pipeline_running(dut: Dut) -> None:
    """Verifica que desvio e JALR exigem o pipeline ativo."""
    await start(dut)
    for name in ("ex_branch_taken", "ex_jalr_taken"):
        held = await step(dut, {name: 1, "pipe_run": 0})
        check_equal(held, 0, name)
    check_equal(await step(dut, {"trap_take": 1, "pipe_run": 0}), 0x3333, "")


@cocotb.test()
async def test_instruction_source_by_region(dut: Dut) -> None:
    """Verifica que a região do PC escolhe a fonte da instrução."""
    await start(dut)
    for address, source, sdram in (
        (BOOT, "boot_memory_data", 0),
        (0xFFC, "boot_memory_data", 0),
        (0x1000, "flash_data", 0),
        (FLASH, "flash_data", 0),
        (SDRAM, "ic_data", 1),
    ):
        await goto(dut, address)
        await apply(dut, {})
        check_equal(int(dut.o_instr.value), IDLE[source], hex(address))
        check_equal(int(dut.o_ic_sel.value), sdram, hex(address))
        check_equal(int(dut.o_instr_valid.value), 1, hex(address))


@cocotb.test()
async def test_icache_miss_replays_the_fetch(dut: Dut) -> None:
    """Verifica que sem a palavra da I-cache o PC volta à instrução."""
    await start(dut)
    await goto(dut, SDRAM)
    for _ in range(3):
        await apply(dut, {"hdu_pc_we": 1, "ic_ready": 0})
        check_equal(int(dut.o_instr_valid.value), 0, "sem resposta")
        check_equal(int(dut.o_replay.value), 0, "ainda não repete")
        check_equal(
            await step(dut, {"hdu_pc_we": 1, "ic_ready": 0}),
            SDRAM + 4,
            "o PC segue",
        )
        await apply(dut, {"hdu_pc_we": 1, "ic_ready": 0, "ifid_pc": SDRAM})
        check_equal(int(dut.o_replay.value), 1, "repete a busca")
        check_equal(
            await step(dut, {"hdu_pc_we": 1, "ic_ready": 0, "ifid_pc": SDRAM}),
            SDRAM,
            "o PC volta",
        )
        # o IF/ID foi limpo pela repetição: a marca de falta cai
        await apply(dut, {"hdu_pc_we": 0, "flush_if_id": 1})
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
    check_equal(await step(dut, {"hdu_pc_we": 1}), SDRAM + 4, "libera")
    await apply(dut, {"hdu_pc_we": 1, "ifid_pc": SDRAM})
    check_equal(int(dut.o_replay.value), 0, "sem falta não repete")


@cocotb.test()
async def test_replay_waits_for_the_pipeline(dut: Dut) -> None:
    """Verifica que, com a HDU parada, a repetição espera."""
    await start(dut)
    await goto(dut, SDRAM)
    await step(dut, {"hdu_pc_we": 1, "ic_ready": 0})
    for _ in range(3):
        await apply(dut, {"hdu_pc_we": 0, "ifid_en": 0, "ifid_pc": SDRAM})
        check_equal(int(dut.o_replay.value), 0, "parada")
        check_equal(
            await step(dut, {"hdu_pc_we": 0, "ifid_en": 0, "ifid_pc": SDRAM}),
            SDRAM + 4,
            "PC parado",
        )
    await apply(dut, {"hdu_pc_we": 1, "ifid_pc": SDRAM})
    check_equal(int(dut.o_replay.value), 1, "repete ao liberar")
    # um desvio tomado na mesma hora tem prioridade sobre a repetição
    check_equal(
        await step(
            dut, {"hdu_pc_we": 1, "ifid_pc": SDRAM, "ex_branch_taken": 1}
        ),
        0x1111,
        "desvio",
    )


@cocotb.test()
async def test_icache_invalidation_is_passed_on(dut: Dut) -> None:
    """Verifica que a invalidação da I-cache é repassada."""
    await start(dut)
    await apply(dut, {"ic_inval": 1})
    check_equal(int(dut.o_ic_inval.value), 1, "invalidação repassada")
