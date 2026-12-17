"""Testa um nível de Dadda: a soma se conserva e a altura cai.

A matriz de entrada preenche, em cada coluna, só a altura do nível
anterior, calculada aqui como no dadda_pkg.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import Prng, check_equal
from tests.python.unittests.dut import Dut

ROUNDS = 200
BOOTH_RADIX = 4


def initial_heights(width: int, radix: int) -> list[int]:
    """Calcula a altura de cada coluna da matriz inicial.

    Parameters
    ----------
    width : int
        data_width.
    radix : int
        Base do recodificador, 2 ou 4.

    Returns
    -------
    list[int]
        Altura por coluna.
    """
    step = radix // 2
    count = (width + step) // step
    columns = 2 * width
    heights = [0] * columns
    constant = 0
    for row in range(count):
        low = row * step
        for col in range(low, min(low + width + 2, columns)):
            heights[col] += 1
        if (radix == BOOTH_RADIX or row == count - 1) and low < columns:
            heights[low] += 1
        if low + width + 1 < columns:
            constant -= 1 << (low + width + 1)
    return [
        height + ((constant % (1 << columns)) >> col & 1)
        for col, height in enumerate(heights)
    ]


def targets(rows: int) -> list[int]:
    """Devolve as alturas alvo dos níveis, da primeira à última.

    Parameters
    ----------
    rows : int
        Altura máxima inicial.

    Returns
    -------
    list[int]
        Termos da sequência de Dadda abaixo de rows, em ordem de uso.
    """
    sequence = [2]
    while (sequence[-1] * 3) // 2 < rows:
        sequence.append((sequence[-1] * 3) // 2)
    return [term for term in reversed(sequence) if term < rows]


def next_heights(heights: list[int], target: int) -> list[int]:
    """Aplica um nível às alturas.

    Parameters
    ----------
    heights : list[int]
        Altura por coluna antes do nível.
    target : int
        Altura alvo do nível.

    Returns
    -------
    list[int]
        Altura por coluna depois do nível.
    """
    result: list[int] = []
    carry = 0
    for height in heights:
        total = height + carry
        excess = max(total - target, 0)
        result.append(total - excess)
        carry = excess // 2 + excess % 2
    return result


def level_heights(
    width: int, radix: int, level: int
) -> tuple[list[int], list[int]]:
    """Calcula as alturas antes e depois de um nível.

    Parameters
    ----------
    width : int
        data_width.
    radix : int
        Base do recodificador.
    level : int
        Nível da redução, de 1 em diante.

    Returns
    -------
    tuple[list[int], list[int]]
        Altura por coluna na entrada e na saída do nível.
    """
    heights = initial_heights(width, radix)
    steps = targets(max(2, *heights))
    for target in steps[: level - 1]:
        heights = next_heights(heights, target)
    return heights, next_heights(heights, steps[level - 1])


def random_matrix(heights: list[int], rows: int, rng: Prng) -> list[int]:
    """Sorteia uma matriz que respeita as alturas.

    Parameters
    ----------
    heights : list[int]
        Altura por coluna.
    rows : int
        Linhas da matriz.
    rng : Prng
        Gerador.

    Returns
    -------
    list[int]
        Uma palavra por linha.
    """
    matrix = [0] * rows
    for col, height in enumerate(heights):
        for row in range(height):
            matrix[row] |= rng.getrandbits(1) << col
    return matrix


def check_heights(out: list[int], after: list[int]) -> None:
    """Exige que nenhum ponto passe da altura de saída.

    Parameters
    ----------
    out : list[int]
        Matriz de saída, uma palavra por linha.
    after : list[int]
        Altura por coluna na saída.
    """
    for col, height in enumerate(after):
        above = sum(word >> col & 1 for word in out[height:])
        check_equal(above, 0, f"column {col} above {height}")


@cocotb.test()
async def test_level_keeps_the_sum(dut: Dut) -> None:
    """A soma módulo 2 ** colunas não muda nem passa do alvo."""
    width, rows = int(dut.data_width.value), len(dut.i_dots)
    before, after = level_heights(
        width, int(dut.radix.value), int(dut.level.value)
    )
    rng = Prng(9)
    for _ in range(ROUNDS):
        matrix = random_matrix(before, rows, rng)
        for row in range(rows):
            dut.i_dots[row].value = matrix[row]
        await Timer(1, unit="ns")
        out = [int(dut.o_dots[row].value) for row in range(rows)]
        modulus = 1 << (2 * width)
        check_equal(sum(out) % modulus, sum(matrix) % modulus, "sum")
        check_heights(out, after)
