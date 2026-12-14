"""Testes do módulo trap_unit.

Qual exceção a instrução em EX levanta e quando ela é tomada.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

OP_SYSTEM, OP_LOAD, OP_STORE, OP_ALU = (
    0b1110011,
    0b0000011,
    0b0100011,
    0b0010011,
)
CAUSE_MISALIGNED_TARGET, CAUSE_ILLEGAL, CAUSE_BREAKPOINT = 0, 2, 3
CAUSE_LOAD_MISALIGNED, CAUSE_STORE_MISALIGNED, CAUSE_ECALL = 4, 6, 11


PORTS = {
    "rd": "i_rd_idx",
    "rs1": "i_rs1_idx",
    "imm12": "i_imm12",
    "ea": "i_ea",
    "cf_taken": "i_cf_taken",
    "cf_target": "i_cf_target",
    "csr_illegal": "i_csr_illegal",
    "valid": "i_ex_valid",
    "run": "i_run",
    "illegal": "i_illegal",
}
DEFAULTS = {
    "rd": 1,
    "rs1": 2,
    "imm12": 0,
    "ea": 0,
    "cf_taken": 0,
    "cf_target": 0,
    "csr_illegal": 0,
    "valid": 1,
    "run": 1,
    "illegal": 0,
}


async def probe(
    dut: Dut, opcode: int = OP_ALU, funct3: int = 0, **inputs: int
) -> tuple[int, int, int, int]:
    """Aplica uma instrução na unidade de exceções.

    As demais entradas vêm por nome, como em PORTS, e as que faltam
    ficam com os valores de DEFAULTS.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    opcode : int
        Opcode da instrução.
    funct3 : int
        Campo funct3 da instrução.
    **inputs
        Outras entradas, por nome de PORTS.

    Returns
    -------
    tuple[int, int, int, int]
        ``take``, ``mret_take``, ``cause`` e ``tval``.

    Raises
    ------
    TypeError
        Se alguma entrada não existir em PORTS.
    """
    unknown = inputs.keys() - PORTS.keys()
    if unknown:
        raise TypeError(f"unknown probe inputs: {sorted(unknown)}")
    values = DEFAULTS | inputs
    dut.i_opcode.value = opcode
    dut.i_funct3.value = funct3
    for name, port in PORTS.items():
        getattr(dut, port).value = values[name]
    await Timer(1, unit="ns")
    return (
        int(dut.o_take.value),
        int(dut.o_mret_take.value),
        int(dut.o_cause.value),
        int(dut.o_tval.value),
    )


async def system(
    dut: Dut, imm12: int, funct3: int = 0, rd: int = 0, rs1: int = 0, **kw: int
) -> tuple[int, int, int, int]:
    """Aplica uma instrução SYSTEM na unidade de exceções.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    imm12 : int
        Imediato de 12 bits (código da instrução ou do CSR).
    funct3 : int
        Campo funct3 da instrução.
    rd : int
        Índice do registrador de destino.
    rs1 : int
        Índice do primeiro registrador fonte.
    **kw
        Outras entradas de ``probe``.

    Returns
    -------
    tuple[int, int, int, int]
        O mesmo resultado de ``probe``.
    """
    return await probe(
        dut, OP_SYSTEM, funct3, rd=rd, rs1=rs1, imm12=imm12, **kw
    )


@cocotb.test()
async def test_ecall_ebreak_mret(dut: Dut) -> None:
    """Verifica ecall, ebreak e mret."""
    check_equal(await system(dut, 0x000), (1, 0, CAUSE_ECALL, 0))
    check_equal(await system(dut, 0x001), (1, 0, CAUSE_BREAKPOINT, 0))
    take, mret, _, _ = await system(dut, 0x302)
    check_equal((take, mret), (0, 1))


@cocotb.test()
async def test_wfi_is_a_nop(dut: Dut) -> None:
    """Verifica que wfi é um nop."""
    take, mret, _, _ = await system(dut, 0x105)
    check_equal((take, mret), (0, 0))


@cocotb.test()
async def test_unsupported_system_is_illegal(dut: Dut) -> None:
    """Verifica que SYSTEM não suportada é ilegal."""
    for imm12, funct3, rd, rs1 in [
        (0x102, 0, 0, 0),  # sret
        (0x000, 0b100, 0, 0),  # funct3 reservado
        (0x000, 0, 1, 0),  # ecall com rd != x0
        (0x000, 0, 0, 1),  # ecall com rs1 != x0
        (0x120, 0, 0, 0),
    ]:  # sfence.vma
        got = await system(dut, imm12, funct3, rd, rs1)
        check_equal(
            got, (1, 0, CAUSE_ILLEGAL, 0), (imm12, funct3, rd, rs1, got)
        )


@cocotb.test()
async def test_csr_illegal_only_for_csr_instructions(
    dut: Dut,
) -> None:
    """Verifica csr_illegal só vale para instruções CSR."""
    check_equal(
        await system(dut, 0x7C0, funct3=0b001, csr_illegal=1),
        (
            1,
            0,
            CAUSE_ILLEGAL,
            0,
        ),
    )
    check_equal((await system(dut, 0x7C0, funct3=0b001, csr_illegal=0))[0], 0)
    # csr_illegal é lixo para uma instrução que não é CSR
    check_equal((await probe(dut, OP_ALU, csr_illegal=1))[0], 0)


@cocotb.test()
async def test_load_store_alignment(dut: Dut) -> None:
    """Verifica o alinhamento de load e store."""
    load_cases: list[tuple[int, list[int], list[int]]] = [
        (0b010, [0, 4, 8], [1, 2, 3]),  # lw
        (0b001, [0, 2, 6], [1, 3, 7]),  # lh
        (0b101, [0, 2], [1, 3]),  # lhu
        (0b000, [0, 1, 2, 3], []),  # lb
        (0b100, [0, 1, 2, 3], []),
    ]  # lbu
    for funct3, ok, bad in load_cases:
        for ea in ok:
            check_equal(
                (await probe(dut, OP_LOAD, funct3, ea=ea))[0],
                0,
                (
                    funct3,
                    ea,
                ),
            )
        for ea in bad:
            check_equal(
                await probe(dut, OP_LOAD, funct3, ea=0x1000 + ea),
                (
                    1,
                    0,
                    CAUSE_LOAD_MISALIGNED,
                    0x1000 + ea,
                ),
                (funct3, ea),
            )
    store_cases: list[tuple[int, list[int], list[int]]] = [
        (0b010, [0, 4], [1, 2, 3]),
        (0b001, [0, 2], [1, 3]),
        (0b000, [0, 1, 2, 3], []),
    ]
    for funct3, ok, bad in store_cases:
        for ea in ok:
            check_equal(
                (await probe(dut, OP_STORE, funct3, ea=ea))[0],
                0,
                (
                    funct3,
                    ea,
                ),
            )
        for ea in bad:
            check_equal(
                await probe(dut, OP_STORE, funct3, ea=0x2000 + ea),
                (
                    1,
                    0,
                    CAUSE_STORE_MISALIGNED,
                    0x2000 + ea,
                ),
                (funct3, ea),
            )


@cocotb.test()
async def test_misaligned_control_flow_target(dut: Dut) -> None:
    """Verifica o alvo desalinhado de desvio e salto."""
    check_equal(
        await probe(dut, cf_taken=1, cf_target=0x8002),
        (
            1,
            0,
            CAUSE_MISALIGNED_TARGET,
            0x8002,
        ),
    )
    check_equal((await probe(dut, cf_taken=1, cf_target=0x8004))[0], 0)
    # um desvio não tomado com alvo desalinhado não gera exceção
    check_equal((await probe(dut, cf_taken=0, cf_target=0x8002))[0], 0)
    # um alvo desalinhado não entra no take sem fluxo de controle
    await probe(dut, cf_taken=1, cf_target=0x8002)
    check_equal(int(dut.o_take_nocf.value), 0)


@cocotb.test()
async def test_taken_only_when_valid_and_running(dut: Dut) -> None:
    """Verifica que só toma com instrução válida e pipeline rodando."""
    check_equal((await system(dut, 0x000, valid=0))[:2], (0, 0))
    check_equal((await system(dut, 0x000, run=0))[:2], (0, 0))
    check_equal((await system(dut, 0x302, valid=0))[:2], (0, 0))
    check_equal((await system(dut, 0x302, run=0))[:2], (0, 0))


@cocotb.test()
async def test_undefined_encoding_is_illegal(dut: Dut) -> None:
    """Verifica que codificação indefinida é ilegal.

    Uma codificação que o decodificador sinaliza gera exceção com causa
    2 e mtval zero, seja qual for o opcode.
    """
    for opcode in (OP_ALU, OP_LOAD, OP_STORE, 0b0000000):
        check_equal(
            await probe(dut, opcode, illegal=1, ea=0x1234),
            (
                1,
                0,
                CAUSE_ILLEGAL,
                0,
            ),
        )
    # um load ou store sinalizado com endereço desalinhado continua
    # sendo instrução ilegal, com mtval zero
    check_equal(
        await probe(dut, OP_LOAD, funct3=0b010, illegal=1, ea=0x1233),
        (
            1,
            0,
            CAUSE_ILLEGAL,
            0,
        ),
    )
    check_equal(
        await probe(dut, OP_STORE, funct3=0b010, illegal=1, ea=0x1233),
        (
            1,
            0,
            CAUSE_ILLEGAL,
            0,
        ),
    )


@cocotb.test()
async def test_undefined_encoding_needs_a_running_valid_instruction(
    dut: Dut,
) -> None:
    """Verifica que bolha ou pipeline parado não toma exceção."""
    check_equal((await probe(dut, illegal=1, valid=0))[0], 0)
    check_equal((await probe(dut, illegal=1, run=0))[0], 0)


@cocotb.test()
async def test_illegal_goes_before_misaligned_target(
    dut: Dut,
) -> None:
    """Verifica que ilegal tem prioridade sobre alvo desalinhado.

    Uma instrução sinalizada com alvo desalinhado gera exceção com
    causa 2 e mtval zero (Tabela 17 do manual privilegiado: instrução
    ilegal sobre endereço de instrução desalinhado).
    """
    take, _, cause, tval = await probe(
        dut, illegal=1, cf_taken=1, cf_target=0x102
    )
    check_equal((take, cause, tval), (1, CAUSE_ILLEGAL, 0))
    take, _, cause, tval = await probe(dut, cf_taken=1, cf_target=0x102)
    check_equal((take, cause, tval), (1, CAUSE_MISALIGNED_TARGET, 0x102))


MAIN_MEMORY = [0x8000, 0x3FFFFF00, 0x40000000, 0x7FFFFFF0, 0xD0000000]
OUTSIDE_MAIN_MEMORY = [0x0, 0xFF0, 0x1000, 0x7FF0]
IN_WORD = [
    (OP_LOAD, 0b001, CAUSE_LOAD_MISALIGNED),
    (OP_LOAD, 0b101, CAUSE_LOAD_MISALIGNED),
    (OP_STORE, 0b001, CAUSE_STORE_MISALIGNED),
]
CROSSING = [
    (OP_LOAD, 0b010, 1, CAUSE_LOAD_MISALIGNED),
    (OP_LOAD, 0b010, 2, CAUSE_LOAD_MISALIGNED),
    (OP_LOAD, 0b010, 3, CAUSE_LOAD_MISALIGNED),
    (OP_LOAD, 0b001, 3, CAUSE_LOAD_MISALIGNED),
    (OP_LOAD, 0b101, 3, CAUSE_LOAD_MISALIGNED),
    (OP_STORE, 0b010, 1, CAUSE_STORE_MISALIGNED),
    (OP_STORE, 0b010, 2, CAUSE_STORE_MISALIGNED),
    (OP_STORE, 0b010, 3, CAUSE_STORE_MISALIGNED),
    (OP_STORE, 0b001, 3, CAUSE_STORE_MISALIGNED),
]


@cocotb.test()
async def test_halfword_inside_a_word_is_executed_in_main_memory(
    dut: Dut,
) -> None:
    """Verifica halfword dentro de uma palavra na memória principal.

    LH, LHU e SH no deslocamento 1 não geram exceção na memória de dados
    nem na janela externa.
    """
    for opcode, funct3, _ in IN_WORD:
        for base in MAIN_MEMORY:
            check_equal(
                (await probe(dut, opcode, funct3, ea=base + 1))[0],
                0,
                (
                    opcode,
                    funct3,
                    hex(base),
                ),
            )


@cocotb.test()
async def test_halfword_inside_a_word_traps_outside_main_memory(
    dut: Dut,
) -> None:
    """Verifica halfword numa palavra fora da memória principal.

    A memória de boot e a memória de instruções direta não executam
    acesso desalinhado, nem dentro de uma palavra.
    """
    for opcode, funct3, cause in IN_WORD:
        for base in OUTSIDE_MAIN_MEMORY:
            check_equal(
                await probe(dut, opcode, funct3, ea=base + 1),
                (
                    1,
                    0,
                    cause,
                    base + 1,
                ),
                (opcode, funct3, hex(base)),
            )


@cocotb.test()
async def test_access_crossing_a_word_is_executed_in_main_memory(
    dut: Dut,
) -> None:
    """Verifica acesso que cruza uma palavra na memória principal.

    Um acesso que cobre duas palavras da memória de dados ou da janela
    externa não gera exceção.
    """
    for opcode, funct3, offset, _ in CROSSING:
        for base in MAIN_MEMORY:
            check_equal(
                (await probe(dut, opcode, funct3, ea=base + offset))[0],
                0,
                (opcode, funct3, offset, hex(base)),
            )


@cocotb.test()
async def test_access_crossing_a_word_traps_outside_main_memory(
    dut: Dut,
) -> None:
    """Verifica acesso que cruza uma palavra fora da memória principal.

    A memória de boot e a memória de instruções direta não executam um
    acesso que cobre duas palavras.
    """
    for opcode, funct3, offset, cause in CROSSING:
        for base in OUTSIDE_MAIN_MEMORY:
            check_equal(
                await probe(dut, opcode, funct3, ea=base + offset),
                (
                    1,
                    0,
                    cause,
                    base + offset,
                ),
                (opcode, funct3, offset, hex(base)),
            )


@cocotb.test()
async def test_access_crossing_into_another_region_traps(
    dut: Dut,
) -> None:
    """Verifica acesso que cruza para outra região.

    As duas palavras devem estar na mesma região: da memória de dados
    para a janela externa, ou do fim do espaço de endereços para o
    início, gera exceção.
    """
    for opcode, funct3, ea, cause in [
        (OP_LOAD, 0b010, 0x3FFFFFFD, CAUSE_LOAD_MISALIGNED),
        (OP_LOAD, 0b001, 0x3FFFFFFF, CAUSE_LOAD_MISALIGNED),
        (OP_STORE, 0b010, 0x3FFFFFFE, CAUSE_STORE_MISALIGNED),
        (OP_STORE, 0b001, 0x3FFFFFFF, CAUSE_STORE_MISALIGNED),
        (OP_LOAD, 0b010, 0xFFFFFFFF, CAUSE_LOAD_MISALIGNED),
        (OP_STORE, 0b001, 0xFFFFFFFF, CAUSE_STORE_MISALIGNED),
    ]:
        check_equal(
            await probe(dut, opcode, funct3, ea=ea),
            (1, 0, cause, ea),
            (
                opcode,
                funct3,
                hex(ea),
            ),
        )
    # a última palavra de cada região ainda aceita um acesso que fica
    # dentro dela
    check_equal((await probe(dut, OP_LOAD, 0b010, ea=0x3FFFFFF9))[0], 0)
    check_equal((await probe(dut, OP_STORE, 0b010, ea=0x7FFFFFF9))[0], 0)
