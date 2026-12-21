"""Testes de traps de load e store no estágio MEM.

Um load ou store que gera trap em MEM descarta a instrução que o segue
em EX.

A exceção de endereço de um load ou store, e a falha de acesso que a
porta externa informa com sua resposta de erro, são decididas no
estágio MEM, então a instrução seguinte já está em EX quando o trap é
tomado.
Cada caso coloca uma instrução com efeito visível logo atrás de um
acesso com falha (escrita de CSR, store, escrita de registrador, desvio
tomado ou desalinhado, multiplicação ou divisão) e retoma o programa depois dela a
partir do handler. O efeito não pode aparecer, o handler deve ver o PC e
o endereço do acesso com falha, e o contador de retirada não pode contar
o acesso nem a instrução atrás dele.

A instrução logo à frente do acesso (um ``addi`` num registrador) já
retirou e precisa manter a escrita, mesmo quando a multiplicação ou a
divisão segura o pipeline no ciclo em que o trap é tomado.
"""

from collections.abc import Callable

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import (
    LOG_BASE,
    MCAUSE,
    MEPC,
    MRET,
    MTVEC,
    NOP,
    csrrs,
    csrrw,
)
from tests.python.unittests.cores.misaligned_half import lh, lw, sh
from tests.python.unittests.cores.mul_div import m_op
from tests.python.unittests.cores.sdram_stall import (
    addi,
    beq,
    jal_self,
    lui,
    r_type,
    sw,
)
from tests.python.unittests.dut import Dut

HANDLER_WORD = 160
MSCRATCH, MTVAL = 0x340, 0x343
MINSTRET, MHPMEVENT3, MHPMCOUNTER3 = 0xB02, 0x323, 0xB03
TAKEN_BRANCH_EVENT = 3
VICTIM_VALUE = 0x123
SCRATCH_RESET = 0
HANDLER_RETIRES = 9
LOG_WORDS = 3

# Registradores do programa.
DMEM, LOG, INSTR_BASE, IMEM_DATA, EXT, EXT_EDGE = 7, 11, 15, 16, 17, 18
VALUE, COUNT, RESUME, KEPT, ELDER = 9, 10, 27, 24, 25
KEPT_VALUE = 0x55
# Endereço que a porta externa responde com erro: nenhum escravo atende.
EXT_ADDRESS = 0x90000000
# A palavra antes dele recebe o acesso; a palavra depois é onde termina
# a segunda metade de um load desalinhado que cruza para a janela.
EXT_EDGE_ADDRESS = EXT_ADDRESS - 3

FAULTS = {
    "load": (lh(24, INSTR_BASE, 1), 4, 0x1001),
    "store": (sh(VALUE, IMEM_DATA, 1), 6, 0x2001),
    "ext_load": (lw(KEPT, EXT, 0), 5, EXT_ADDRESS),
    "ext_store": (sw(VALUE, EXT, 0), 7, EXT_ADDRESS),
    "ext_cross_load": (lw(KEPT, EXT, 1), 5, EXT_ADDRESS + 1),
    "ext_cross_second": (lw(KEPT, EXT_EDGE, 0), 5, EXT_EDGE_ADDRESS),
}


def _victims() -> dict[str, int]:
    """Devolva as instruções que não podem deixar rastro, por nome.

    Returns
    -------
    dict[str, int]
        Palavra de cada instrução vítima, indexada pelo nome.
    """
    return {
        "csr": csrrw(0, MSCRATCH, VALUE),
        "store": sw(VALUE, DMEM, 0x300),
        "register": addi(COUNT, COUNT, 1),
        "branch": beq(0, 0, 8),
        "mul": m_op("mul", COUNT, VALUE, VALUE),
        "div": m_op("divu", COUNT, VALUE, VALUE),
        "misaligned_branch": beq(0, 0, 6),
    }


def _prologue() -> list[int]:
    """Devolva a preparação: handler, bases, valor da vítima e evento.

    Returns
    -------
    list[int]
        Palavras do prólogo do programa.
    """
    return [
        NOP,
        addi(5, 0, HANDLER_WORD * 4),
        csrrw(0, MTVEC, 5),
        lui(DMEM, DATA_BASE >> 12),
        lui(LOG, LOG_BASE >> 12),
        addi(LOG, LOG, LOG_BASE & 0xFFF),
        lui(INSTR_BASE, 1),
        lui(IMEM_DATA, 2),
        lui(EXT, EXT_ADDRESS >> 12),
        lui(EXT_EDGE, EXT_ADDRESS >> 12),
        addi(EXT_EDGE, EXT_EDGE, -3),
        addi(KEPT, 0, KEPT_VALUE),
        addi(VALUE, 0, VICTIM_VALUE),
        addi(5, 0, TAKEN_BRANCH_EVENT),
        csrrw(0, MHPMEVENT3, 5),
    ]


def _case(start: int, fault: int, victim: int) -> list[int]:
    """Devolva as palavras de um caso, a partir da palavra start.

    O caso lê o minstret, escreve o registrador ELDER na instrução logo
    à frente do acesso, executa o acesso com falha e a vítima, e o
    handler retoma logo depois da vítima, onde o minstret é lido de novo
    e a diferença é gravada na primeira palavra da memória de dados.

    Parameters
    ----------
    start : int
        Índice da palavra em que o caso começa.
    fault : int
        Instrução de acesso que gera a falha.
    victim : int
        Instrução colocada logo atrás do acesso.

    Returns
    -------
    list[int]
        Palavras do caso.
    """
    resume = start + 6
    return [
        addi(RESUME, 0, 4 * resume),
        csrrs(20, MINSTRET, 0),
        addi(ELDER, ELDER, 1),
        fault,
        victim,
        NOP,
        csrrs(21, MINSTRET, 0),
        r_type(22, 0, 21, 20, 0x20),
        sw(22, DMEM, 0),
    ]


def _handler() -> list[int]:
    """Devolva o handler: registra o trap e retoma em x27.

    Returns
    -------
    list[int]
        Palavras do handler.
    """
    return [
        csrrs(6, MCAUSE, 0),
        sw(6, LOG, 0),
        csrrs(28, MEPC, 0),
        sw(28, LOG, 4),
        csrrs(29, MTVAL, 0),
        sw(29, LOG, 8),
        addi(LOG, LOG, 4 * LOG_WORDS),
        csrrw(0, MEPC, RESUME),
        MRET,
    ]


def _epilogue() -> list[int]:
    """Devolva as leituras dos efeitos, gravadas depois dos casos.

    Returns
    -------
    list[int]
        Palavras do epílogo.
    """
    return [
        csrrs(23, MSCRATCH, 0),
        sw(23, DMEM, 0x200),
        csrrs(23, MHPMCOUNTER3, 0),
        sw(23, DMEM, 0x204),
        sw(COUNT, DMEM, 0x208),
        sw(KEPT, DMEM, 0x20C),
        sw(ELDER, DMEM, 0x210),
        addi(14, 0, 1),
        sw(14, DMEM, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]


def build(fault_name: str, victim_name: str) -> tuple[list[int], int]:
    """Monte o programa de um caso e o PC do seu acesso.

    Parameters
    ----------
    fault_name : str
        Nome do acesso com falha, chave de FAULTS.
    victim_name : str
        Nome da instrução vítima.

    Returns
    -------
    tuple[list[int], int]
        Palavras do programa e PC do acesso com falha.
    """
    fault, _, _ = FAULTS[fault_name]
    program = _prologue()
    access_pc = 4 * (len(program) + 3)
    program += _case(len(program), fault, _victims()[victim_name])
    program += _epilogue()
    check_true(len(program) < HANDLER_WORD, len(program))
    program += [NOP] * (HANDLER_WORD - len(program)) + _handler()
    return program, access_pc


async def _run(
    dut: Dut,
    fault_name: str,
    victim_name: str,
    stall_for: Callable[[int], int] | None = None,
) -> None:
    """Execute um caso e confira o que o acesso com falha deixa.

    Parameters
    ----------
    dut : Dut
        Dispositivo sob teste.
    fault_name : str
        Nome do acesso com falha, chave de FAULTS.
    victim_name : str
        Nome da instrução vítima.
    stall_for : callable, optional
        Função que dá os ciclos de espera da memória externa.
    """
    program, access_pc = build(fault_name, victim_name)
    _, cause, address = FAULTS[fault_name]
    external: dict[int, int] = {}
    dmem = await run_program(
        dut,
        program,
        max_cycles=3000,
        sdram=external,
        sdram_stall=stall_for,
        sdram_error=lambda address: address >= EXT_ADDRESS,
    )
    name = f"{fault_name} then {victim_name}"
    check_equal(external, {}, f"{name}: the external memory changed")
    check_equal(
        dmem.get(DATA_BASE + 0x20C), KEPT_VALUE, f"{name}: load result"
    )
    check_equal(dmem.get(LOG_BASE), cause, f"{name}: mcause")
    check_equal(dmem.get(LOG_BASE + 4), access_pc, f"{name}: mepc")
    check_equal(dmem.get(LOG_BASE + 8), address, f"{name}: mtval")
    check_true(LOG_BASE + 12 not in dmem, f"{name}: more than one trap")
    check_equal(dmem.get(DATA_BASE + 0x200), SCRATCH_RESET, f"{name}: CSR")
    check_equal(dmem.get(DATA_BASE + 0x204), 0, f"{name}: branch counted")
    check_equal(dmem.get(DATA_BASE + 0x208), 0, f"{name}: register written")
    check_true(DATA_BASE + 0x300 not in dmem, f"{name}: store written")
    check_equal(
        dmem.get(DATA_BASE + 0x210), 1, f"{name}: the older write was lost"
    )
    check_equal(
        dmem.get(DATA_BASE),
        2 + HANDLER_RETIRES,
        f"{name}: retired instructions between the two reads",
    )


@cocotb.test()
async def test_load_trap_discards_a_csr_write(dut: Dut) -> None:
    """Verifica que escrita de CSR após load com trap não confirma."""
    await _run(dut, "load", "csr")


@cocotb.test()
async def test_load_trap_discards_a_store(dut: Dut) -> None:
    """Verifica que store após load com trap não escreve."""
    await _run(dut, "load", "store")


@cocotb.test()
async def test_load_trap_discards_a_register_write(
    dut: Dut,
) -> None:
    """Verifica que escrita de registrador após load com trap cai."""
    await _run(dut, "load", "register")


@cocotb.test()
async def test_load_trap_discards_a_taken_branch(dut: Dut) -> None:
    """Verifica que desvio tomado após load com trap não é contado."""
    await _run(dut, "load", "branch")


@cocotb.test()
async def test_store_trap_discards_a_csr_write(dut: Dut) -> None:
    """Verifica que escrita de CSR após store com trap não confirma."""
    await _run(dut, "store", "csr")


@cocotb.test()
async def test_store_trap_discards_a_store(dut: Dut) -> None:
    """Verifica que store após store com trap não escreve."""
    await _run(dut, "store", "store")


@cocotb.test()
async def test_store_trap_discards_a_register_write(
    dut: Dut,
) -> None:
    """Verifica que escrita de registrador após store com trap cai."""
    await _run(dut, "store", "register")


@cocotb.test()
async def test_store_trap_discards_a_taken_branch(
    dut: Dut,
) -> None:
    """Verifica que desvio tomado após store com trap cai."""
    await _run(dut, "store", "branch")


@cocotb.test()
async def test_external_load_error_discards_a_csr_write(
    dut: Dut,
) -> None:
    """Verifica que escrita de CSR após load com erro cai."""
    await _run(dut, "ext_load", "csr")


@cocotb.test()
async def test_external_load_error_discards_a_store(
    dut: Dut,
) -> None:
    """Verifica que store após load com erro não escreve."""
    await _run(dut, "ext_load", "store")


@cocotb.test()
async def test_external_load_error_discards_a_register_write(
    dut: Dut,
) -> None:
    """Verifica que escrita de registrador após load com erro cai."""
    await _run(dut, "ext_load", "register")


@cocotb.test()
async def test_external_load_error_discards_a_taken_branch(
    dut: Dut,
) -> None:
    """Verifica que desvio tomado após load com erro cai."""
    await _run(dut, "ext_load", "branch")


@cocotb.test()
async def test_external_store_error_discards_a_csr_write(
    dut: Dut,
) -> None:
    """Verifica que escrita de CSR após store com erro cai."""
    await _run(dut, "ext_store", "csr")


@cocotb.test()
async def test_external_store_error_discards_a_store(
    dut: Dut,
) -> None:
    """Verifica que store após store com erro não escreve."""
    await _run(dut, "ext_store", "store")


@cocotb.test()
async def test_external_store_error_discards_a_register_write(
    dut: Dut,
) -> None:
    """Verifica que escrita de registrador após store com erro cai."""
    await _run(dut, "ext_store", "register")


@cocotb.test()
async def test_external_store_error_discards_a_taken_branch(
    dut: Dut,
) -> None:
    """Verifica que desvio tomado após store com erro cai."""
    await _run(dut, "ext_store", "branch")


@cocotb.test()
async def test_external_error_after_wait_cycles(dut: Dut) -> None:
    """Verifica o erro externo chegando depois de ciclos de espera."""
    for stall in (1, 3, 6):
        await _run(dut, "ext_load", "register", lambda _n, s=stall: s)
        await _run(dut, "ext_store", "branch", lambda _n, s=stall: s)
        await _run(dut, "ext_load", "csr", lambda _n, s=stall: s)


@cocotb.test()
async def test_misaligned_load_with_an_error_in_the_first_word(
    dut: Dut,
) -> None:
    """Verifica o erro na primeira palavra de um load que cruza."""
    for victim in ("csr", "store", "register", "branch"):
        await _run(dut, "ext_cross_load", victim)


@cocotb.test()
async def test_misaligned_load_with_an_error_in_the_second_word(
    dut: Dut,
) -> None:
    """Verifica o erro na segunda palavra de um load que cruza.

    A primeira palavra responde, a segunda não: o load toma a falha com
    o endereço do acesso e não escreve nenhum registrador.
    """
    for victim in ("csr", "store", "register", "branch"):
        await _run(dut, "ext_cross_second", victim)


@cocotb.test()
async def test_trap_behind_a_multiplication(dut: Dut) -> None:
    """Verifica que a multiplicação atrás do trap não perde a escrita anterior.

    O ``mul`` segura o pipeline no ciclo em que o acesso com falha em MEM
    toma o trap; o ``addi`` que já está em WB precisa chegar ao banco.
    """
    for fault in FAULTS:
        await _run(dut, fault, "mul")


@cocotb.test()
async def test_trap_behind_a_division(dut: Dut) -> None:
    """Verifica que a divisão atrás do trap não perde a escrita anterior.

    O ``divu`` segura o pipeline várias vezes, e a escrita do ``addi``
    à frente do acesso precisa sobreviver ao trap tomado nesse ciclo.
    """
    for fault in FAULTS:
        await _run(dut, fault, "div")
        await _run(dut, fault, "div", lambda _n: 2)


@cocotb.test()
async def test_trap_behind_a_misaligned_branch(dut: Dut) -> None:
    """Verifica que o desvio desalinhado atrás do trap não perde a escrita.

    O desvio com alvo desalinhado gasta um ciclo a mais em EX, e esse
    ciclo não pode segurar o trap tomado em MEM.
    """
    for fault in FAULTS:
        await _run(dut, fault, "misaligned_branch")
        await _run(dut, fault, "misaligned_branch", lambda _n: 2)
