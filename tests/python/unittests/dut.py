"""Tipo estrutural do módulo sob teste dos testes cocotb.

O ``Dut`` do cocotb devolve ``SimHandleBase`` em qualquer
atributo, tipo que não tem ``value``. As portas dos módulos testados
são sinais lógicos, então este protocolo descreve o acesso por nome como
``LogicArrayObject`` e o clock ``i_clk`` como ``LogicObject``.
"""

from functools import reduce
from typing import Protocol

from cocotb.handle import LogicArrayObject, LogicObject


class Dut(Protocol):
    """Módulo sob teste, com as portas acessadas por nome.

    Attributes
    ----------
    i_clk : cocotb.handle.LogicObject
        Clock do módulo.
    """

    i_clk: LogicObject

    def __getattr__(self, name: str) -> LogicArrayObject:
        """Devolve a porta ``name`` do módulo.

        Parameters
        ----------
        name : str
            Nome da porta.

        Returns
        -------
        cocotb.handle.LogicArrayObject
            Sinal da porta.
        """
        ...


def signal(dut: Dut, name: str) -> LogicArrayObject:
    """Devolve a porta ``name``, ou o campo de um record de porta.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    name : str
        Nome da porta, ou ``porta.campo`` para um record.

    Returns
    -------
    cocotb.handle.LogicArrayObject
        Sinal da porta ou do campo.
    """
    handle: LogicArrayObject = reduce(getattr, name.split("."), dut)
    return handle
