"""Auxiliares compartilhados pelos testes cocotb."""

import logging
from collections.abc import Sequence
from typing import TypeVar

_T = TypeVar("_T")
_LOG = logging.getLogger("cocotb.tests")


def log_info(message: str) -> None:
    """Registra uma mensagem informativa na árvore de logs do cocotb.

    Parameters
    ----------
    message : str
        Texto a registrar.
    """
    _LOG.info("%s", message)


def check_equal(
    actual: object, expected: object, message: object = ""
) -> None:
    """Levanta AssertionError quando actual difere de expected.

    A mensagem pode ser qualquer valor (uma tupla das entradas, por
    exemplo); ela só é formatada no texto da falha.

    Parameters
    ----------
    actual : object
        Valor obtido.
    expected : object
        Valor esperado.
    message : object
        Contexto exibido na falha.

    Raises
    ------
    AssertionError
        Se ``actual`` for diferente de ``expected``.
    """
    if actual != expected:
        raise AssertionError(f"{actual!r} != {expected!r}: {message}")


def check_true(condition: object, message: object = "") -> None:
    """Levanta AssertionError quando a condição é falsa.

    Parameters
    ----------
    condition : object
        Condição que deve ser verdadeira.
    message : object
        Contexto exibido na falha.

    Raises
    ------
    AssertionError
        Se ``condition`` for falsa.
    """
    if not condition:
        raise AssertionError(message)


def pseudo_random(seed: int, count: int, bits: int) -> list[int]:
    """Devolve count inteiros determinísticos da largura dada.

    Usa um gerador xorshift64, de modo que os vetores são
    reproduzíveis sem recorrer ao gerador `random`, inadequado
    criptograficamente.

    Parameters
    ----------
    seed : int
        Semente inicial; zero vira 1.
    count : int
        Quantidade de valores gerados.
    bits : int
        Largura em bits de cada valor.

    Returns
    -------
    list[int]
        Valores gerados.
    """
    state = seed or 1
    mask64 = (1 << 64) - 1
    values: list[int] = []
    for _ in range(count):
        state ^= (state << 13) & mask64
        state ^= state >> 7
        state ^= (state << 17) & mask64
        values.append(state & ((1 << bits) - 1))
    return values


class Prng:
    """Gerador xorshift64 determinístico para estímulos reproduzíveis.

    Parameters
    ----------
    seed : int
        Semente que inicia a sequência.
    """

    def __init__(self, seed: int) -> None:
        self.state = (seed & ((1 << 64) - 1)) or 1

    def getrandbits(self, bits: int) -> int:
        """Devolve um inteiro da largura em bits dada.

        Parameters
        ----------
        bits : int
            Largura em bits do valor.

        Returns
        -------
        int
            Valor pseudoaleatório.
        """
        mask64 = (1 << 64) - 1
        self.state ^= (self.state << 13) & mask64
        self.state ^= self.state >> 7
        self.state ^= (self.state << 17) & mask64
        return (self.state >> (64 - bits)) if bits else 0

    def randrange(self, start: int, stop: int | None = None) -> int:
        """Devolve um inteiro em [start, stop), ou em [0, start).

        Parameters
        ----------
        start : int
            Início do intervalo, ou o limite se ``stop`` for None.
        stop : int | None
            Fim exclusivo do intervalo.

        Returns
        -------
        int
            Valor pseudoaleatório no intervalo.
        """
        if stop is None:
            start, stop = 0, start
        return start + self.getrandbits(32) % (stop - start)

    def randint(self, low: int, high: int) -> int:
        """Devolve um inteiro em [low, high].

        Parameters
        ----------
        low : int
            Limite inferior, inclusivo.
        high : int
            Limite superior, inclusivo.

        Returns
        -------
        int
            Valor pseudoaleatório no intervalo.
        """
        return self.randrange(low, high + 1)

    def choice(self, sequence: Sequence[_T]) -> _T:
        """Devolve um elemento da sequência.

        Parameters
        ----------
        sequence : Sequence
            Sequência não vazia da qual sortear.

        Returns
        -------
        T
            Elemento sorteado.
        """
        return sequence[self.randrange(len(sequence))]
