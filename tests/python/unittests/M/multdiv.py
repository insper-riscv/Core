"""Testa as oito operações RV32M atrás do stall usado pelo núcleo.

multdiv: as oito operações RV32M atrás do stall que o núcleo usa.

O teste mantém os operandos e o funct3 como o EX faz: a instrução
fica afirmada enquanto o stall está alto e por um ciclo em que o stall
já caiu, e a próxima instrução a substitui na borda seguinte.
"""

from collections.abc import Sequence

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import Prng, check_equal, check_true
from tests.python.unittests.dut import Dut
from tests.python.unittests.M.muldiv_fusion import expected_hit

FIRST_DIV_FUNCT3 = 4
SIGNED_DIV_FUNCT3 = (4, 6)
INT_MIN = 0x80000000
ALL_ONES = 0xFFFFFFFF
MIN_FUSED_PAIRS = 10

MASK = 0xFFFFFFFF
TIMEOUT_CYCLES = 100
OPS = ("mul", "mulh", "mulhsu", "mulhu", "div", "divu", "rem", "remu")
EDGES = (0, 1, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF)


def _signed(value: int) -> int:
    return value - (1 << 32) if value >> 31 else value


MULTIPLY_OPS = ("mul", "mulh", "mulhsu", "mulhu")


def _multiply(op: str, a: int, b: int) -> int:
    """Devolve o resultado da multiplicação, em 32 bits."""
    sa, sb = _signed(a), _signed(b)
    product = {
        "mul": a * b,
        "mulh": (sa * sb) >> 32,
        "mulhsu": (sa * b) >> 32,
        "mulhu": (a * b) >> 32,
    }[op]
    return product & MASK


def _divide(op: str, a: int, b: int) -> int:
    """Devolve o resultado da divisão, em 32 bits."""
    if b == 0:
        return MASK if op in ("div", "divu") else a
    if op in ("divu", "remu"):
        return (a // b if op == "divu" else a % b) & MASK
    return _divide_signed(op, _signed(a), _signed(b))


def _divide_signed(op: str, sa: int, sb: int) -> int:
    """Devolve a divisão com sinal por um divisor não nulo."""
    if sa == -(1 << 31) and sb == -1:
        return 0x80000000 if op == "div" else 0
    quotient = abs(sa) // abs(sb)
    if (sa < 0) != (sb < 0):
        quotient = -quotient
    return (quotient if op == "div" else sa - quotient * sb) & MASK


def model(funct3: int, a: int, b: int) -> int:
    """Calcula o resultado RV32M da operação, como padrão de 32 bits.

    Parameters
    ----------
    funct3 : int
        Campo funct3 que escolhe a operação.
    a : int
        Primeiro operando, sem sinal, em 32 bits.
    b : int
        Segundo operando, sem sinal, em 32 bits.

    Returns
    -------
    int
        Resultado esperado, em 32 bits.
    """
    op = OPS[funct3]
    if op in MULTIPLY_OPS:
        return _multiply(op, a, b)
    return _divide(op, a, b)


RECORD: list[tuple[int, int, int] | None] = [None]


async def _reset(dut: Dut) -> None:
    RECORD[0] = None
    cocotb.start_soon(Clock(dut.i_clk, 10, unit="ns").start())
    dut.i_rst.value = 1
    dut.i_valid.value = 0
    dut.i_is_muldiv.value = 0
    dut.i_funct3.value = 0
    dut.i_a.value = 0
    dut.i_b.value = 0
    for _ in range(3):
        await RisingEdge(dut.i_clk)
    dut.i_rst.value = 0
    await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")


async def execute(dut: Dut, funct3: int, a: int, b: int) -> tuple[int, int]:
    """Apresenta uma instrução no EX até o stall cair.

    Na volta, a instrução ainda está no EX no ciclo em que o stall
    caiu, como no núcleo, e o relógio ainda não chegou à borda que a
    move adiante.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    funct3 : int
        Campo funct3 da operação.
    a : int
        Primeiro operando.
    b : int
        Segundo operando.

    Returns
    -------
    tuple[int, int]
        Resultado e número de ciclos de stall.
    """
    dut.i_valid.value = 1
    dut.i_is_muldiv.value = 1
    dut.i_funct3.value = funct3
    dut.i_a.value = a
    dut.i_b.value = b
    await Timer(1, unit="ns")
    check_equal(
        int(dut.o_stall.value), 1, "the stall must rise in the first cycle"
    )
    stalled = 0
    while int(dut.o_stall.value):
        stalled += 1
        check_true(stalled < TIMEOUT_CYCLES, "the stall never fell")
        await RisingEdge(dut.i_clk)
        await Timer(1, unit="ns")
    return int(dut.o_result.value), stalled


async def retire(dut: Dut, gap: int) -> None:
    """Passa à borda que move a instrução adiante.

    Depois dela seguem gap ciclos de bolha.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    gap : int
        Número de ciclos de bolha após a borda.
    """
    await RisingEdge(dut.i_clk)
    dut.i_valid.value = 0
    dut.i_is_muldiv.value = 0
    for _ in range(gap):
        await RisingEdge(dut.i_clk)
    await Timer(1, unit="ns")


async def _check(
    dut: Dut, funct3: int, pairs: Sequence[tuple[int, int]], gap: int
) -> None:
    for a, b in pairs:
        got, _ = await execute(dut, funct3, a, b)
        want = model(funct3, a, b)
        check_equal(
            got,
            want,
            f"{OPS[funct3]} {a:#010x}, {b:#010x}: got {got:#010x}, expected "
            f"{want:#010x}",
        )
        await retire(dut, gap)


@cocotb.test()
async def test_every_operation_on_edge_operands(dut: Dut) -> None:
    """Verifica toda operação em operandos de borda.

    As oito operações em todo par de operandos de borda, com uma bolha
    entre as instruções.
    """
    await _reset(dut)
    for funct3 in range(8):
        await _check(
            dut, funct3, [(a, b) for a in EDGES for b in EDGES], gap=1
        )


@cocotb.test()
async def test_back_to_back(dut: Dut) -> None:
    """Verifica instruções consecutivas.

    A próxima instrução começa na borda seguinte à anterior, sem
    bolha.
    """
    await _reset(dut)
    rng = Prng(7)
    for _ in range(100):
        funct3 = rng.randrange(8)
        await _check(
            dut, funct3, [(rng.getrandbits(32), rng.getrandbits(32))], gap=0
        )


@cocotb.test()
async def test_stall_length(dut: Dut) -> None:
    """Verifica a duração do stall.

    O stall dura a latência do operador mais a captura: fixo na
    multiplicação e, na divisão, função dos bits do dividendo.
    """
    await _reset(dut)
    for i, funct3 in enumerate((0, 3, 4, 7)):
        want = full_stall(dut, funct3, 12345 + i, 678)
        _, stalled = await execute(dut, funct3, 12345 + i, 678)
        cocotb.log.info("%s: %d stall cycles", OPS[funct3], stalled)
        check_equal(
            stalled,
            want,
            f"{OPS[funct3]} stalled {stalled} cycles, expected {want}",
        )
        await retire(dut, 1)


@cocotb.test()
async def test_no_stall_without_a_valid_m_instruction(
    dut: Dut,
) -> None:
    """Verifica que uma bolha ou instrução não M nunca gera stall."""
    await _reset(dut)
    for valid, is_muldiv in ((0, 1), (1, 0), (0, 0)):
        dut.i_valid.value = valid
        dut.i_is_muldiv.value = is_muldiv
        for _ in range(5):
            await RisingEdge(dut.i_clk)
            await Timer(1, unit="ns")
            check_equal(int(dut.o_stall.value), 0)


FUSED_STALL = 3
SPECIAL_STALL = 4
ASIC_ITER = 1


def is_mult(funct3: int) -> bool:
    """Indica se o funct3 é de uma multiplicação.

    Parameters
    ----------
    funct3 : int
        Campo funct3 da operação.

    Returns
    -------
    bool
        Verdadeiro para mul, mulh, mulhsu e mulhu.
    """
    return funct3 < FIRST_DIV_FUNCT3


def multiply_stall(dut: Dut) -> int:
    """Calcula o stall de uma multiplicação pelos generics.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.

    Returns
    -------
    int
        Latência do circuito escolhido mais um ciclo.
    """
    if int(dut.mul_impl.value) == ASIC_ITER:
        step = int(dut.mul_radix.value) // 2
        return (32 + step) // step + 3
    return int(dut.mul_stages.value) + 2


def full_stall(dut: Dut, funct3: int, a: int, b: int) -> int:
    """Calcula o stall de uma operação executada por inteiro.

    Uma divisão por zero ou um overflow é curto.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    funct3 : int
        Campo funct3 da operação.
    a : int
        Primeiro operando.
    b : int
        Segundo operando.

    Returns
    -------
    int
        Número de ciclos de stall esperado.
    """
    if is_mult(funct3):
        return multiply_stall(dut)
    special = b == 0 or (
        funct3 in SIGNED_DIV_FUNCT3 and a == INT_MIN and b == ALL_ONES
    )
    if special:
        return SPECIAL_STALL
    magnitude = a
    if funct3 in SIGNED_DIV_FUNCT3:
        magnitude = abs(_signed(a))
    step = int(dut.div_radix.value) // 2
    return 5 + (magnitude.bit_length() + step - 1) // step


def fuses(
    record: tuple[int, int, int] | None, funct3: int, a: int, b: int
) -> bool:
    """Modela a regra de fusão.

    Fundem-se os mesmos valores, da mesma família, em outra operação.

    Parameters
    ----------
    record : tuple[int, int, int] | None
        Última operação completa, como (a, b, funct3), ou None.
    funct3 : int
        Campo funct3 da nova operação.
    a : int
        Primeiro operando.
    b : int
        Segundo operando.

    Returns
    -------
    bool
        Verdadeiro se a operação deve fundir com a anterior.
    """
    if record is None:
        return False
    ra, rb, rf = record
    if (a, b) != (ra, rb) or funct3 == rf:
        return False
    return bool(expected_hit(rf, funct3, (a, b)))


async def run_sequence(
    dut: Dut, ops: list[tuple[int, int, int]], gap: int
) -> int:
    """Executa (funct3, a, b) em ordem, conferindo valor e stall.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    ops : list[tuple[int, int, int]]
        Operações (funct3, a, b) a executar.
    gap : int
        Ciclos de bolha entre as instruções.

    Returns
    -------
    int
        Quantidade de operações que fundiram com a anterior.
    """
    fused_count = 0
    for funct3, a, b in ops:
        want_fused = fuses(RECORD[0], funct3, a, b)
        got, stalled = await execute(dut, funct3, a, b)
        check_equal(
            got,
            model(funct3, a, b),
            f"{OPS[funct3]} {a:#010x}, {b:#010x}: got {got:#010x}, expected "
            f"{model(funct3, a, b):#010x}",
        )
        want_stall = (
            FUSED_STALL if want_fused else full_stall(dut, funct3, a, b)
        )
        check_equal(
            stalled,
            want_stall,
            f"{OPS[funct3]} {a:#010x}, {b:#010x} stalled {stalled} cycles, "
            f"expected {want_stall}",
        )
        if want_fused:
            fused_count += 1
        else:
            RECORD[0] = (a, b, funct3)
        await retire(dut, gap)
    return fused_count


PAIRS = (
    (1, 0),
    (0, 1),
    (2, 0),
    (0, 2),
    (3, 0),
    (0, 3),
    (1, 2),
    (2, 1),
    (1, 3),
    (3, 1),
    (2, 3),
    (3, 2),
    (4, 6),
    (6, 4),
    (5, 7),
    (7, 5),
)
VALUES = (
    (0x12345678, 0x9ABCDEF0),
    (0xFFFFFFFB, 7),
    (7, 0xFFFFFFFB),
    (0x80000000, 0xFFFFFFFF),
    (0x80000000, 0x80000000),
    (0xFFFFFFFF, 0xFFFFFFFF),
    (100, 0),
    (0, 100),
)


@cocotb.test()
async def test_every_recommended_pair_fuses(dut: Dut) -> None:
    """Verifica que todo par de uma família funde.

    Cada par, nas duas ordens, roda uma vez: o segundo custa 3 ciclos
    de stall. A exceção é a parte alta pedida depois de um produto que
    leu um operando negativo com outro sinal; a ordem que o manual
    recomenda (MULH* antes de MUL) sempre funde.
    """
    await _reset(dut)
    for gap in (0, 1):
        for first, second in PAIRS:
            for a, b in VALUES:
                count = await run_sequence(
                    dut, [(first, a, b), (second, a, b)], gap
                )
                check_equal(
                    count,
                    expected_hit(first, second, (a, b)),
                    f"{OPS[first]} then {OPS[second]} {a:#x}, {b:#x}",
                )
                await retire(dut, 0)


@cocotb.test()
async def test_what_does_not_fuse(dut: Dut) -> None:
    """Verifica o que não funde.

    A repetição da mesma operação, outros valores, outra família ou
    outro modo de sinal rodam por inteiro.
    """
    await _reset(dut)
    a, b = 0xFFFFFFF1, 7
    cases = [
        [(4, a, b), (4, a, b)],
        [(0, a, b), (0, a, b)],
        [(4, a, b), (6, a, b + 1)],
        [(4, a, b), (6, a + 1, b)],
        [(4, a, b), (7, a, b)],
        [(5, a, b), (6, a, b)],
        [(0, a, b), (4, a, b)],
        [(4, a, b), (1, a, b)],
        [(1, a, b), (6, a, b)],
    ]
    for ops in cases:
        # uma operação sem relação primeiro, para que o registro do
        # caso anterior se perca
        await run_sequence(dut, [(0, 0x1111, 0x2222)], 1)
        check_equal(await run_sequence(dut, ops, 1), 0, ops)
        await retire(dut, 0)


@cocotb.test()
async def test_another_operation_in_between_breaks_the_pair(
    dut: Dut,
) -> None:
    """Verifica que outra operação no meio quebra o par.

    O registro guarda só a última operação: DIV, MUL, REM com os mesmos
    valores roda o REM por inteiro.
    """
    await _reset(dut)
    ops = [(4, 1000, 7), (0, 1000, 7), (6, 1000, 7)]
    check_equal(await run_sequence(dut, ops, 1), 0)
    ops = [(4, 55, 7), (0, 1000, 9), (6, 55, 7)]
    check_equal(await run_sequence(dut, ops, 1), 0)


@cocotb.test()
async def test_fused_operation_keeps_the_record(dut: Dut) -> None:
    """Verifica que a operação fundida mantém o registro.

    Depois de um par fundido o registro ainda guarda a primeira
    operação: três operações fundem duas vezes.
    """
    await _reset(dut)
    ops = [
        (1, 0x89ABCDEF, 0x1234567),
        (0, 0x89ABCDEF, 0x1234567),
        (2, 0x89ABCDEF, 0x1234567),
    ]
    check_equal(await run_sequence(dut, ops, 1), 2)


@cocotb.test()
async def test_random_sequences_repeat_values(dut: Dut) -> None:
    """Verifica sequências aleatórias que repetem valores.

    Operações aleatórias sobre poucos valores repetidos batem com o
    modelo, em valor e em duração do stall.
    """
    await _reset(dut)
    rng = Prng(11)
    pool = [(rng.getrandbits(32), rng.getrandbits(32)) for _ in range(3)] + [
        (EDGES[3], EDGES[4]),
        (9, 0),
    ]
    fused = 0
    for _ in range(100):
        ops: list[tuple[int, int, int]] = []
        for _ in range(8):
            a, b = rng.choice(pool)
            ops.append((rng.randrange(8), a, b))
        fused += await run_sequence(dut, ops, rng.choice((0, 1)))
    check_true(
        fused > MIN_FUSED_PAIRS,
        "the random sequences never reached the fusion",
    )
