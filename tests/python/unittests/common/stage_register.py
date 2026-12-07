"""Verificação comum dos registradores de estágio do pipeline.

Os registradores IF/ID, ID/EX, EX/MEM e MEM/WB têm o mesmo contrato:
capturam as entradas na borda de subida quando habilitados, mantêm o
estado em stall e limpam os bits de controle com flush ou reset (que têm
prioridade). Os campos de dados, declarados em `keep`, não são limpos:
só têm habilitação.
Cada teste de entidade declara os campos do seu registrador e, se
houver, as saídas derivadas, e chama check_stage_register.
"""

from collections.abc import Callable

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

from tests.python.unittests.checks import Prng, check_equal
from tests.python.unittests.dut import Dut


def no_derived(_values: dict[str, int]) -> dict[str, int]:
    """Devolve as saídas derivadas de um registrador que não tem.

    Parameters
    ----------
    _values : dict[str, int]
        Valores capturados (ignorados).

    Returns
    -------
    dict
        Dicionário vazio.
    """
    return {}


class StageRegister:
    """Modelo e acesso ao registrador de estágio sob teste.

    Os campos são pares i_<nome> e o_<nome> de mesma largura. As saídas
    derivadas (sem entrada homônima) vêm de uma função das entradas.

    Parameters
    ----------
    dut : Dut
        Registrador de estágio sob teste.
    fields : dict[str, int]
        Largura de cada campo, por nome.
    derived : callable or None
        Função das entradas que dá as saídas derivadas.
    keep : dict[str, int] or None
        Mapa do nome de cada campo de dados à máscara dos bits que
        flush e reset não limpam.
    """

    def __init__(
        self,
        dut: Dut,
        fields: dict[str, int],
        derived: Callable[[dict[str, int]], dict[str, int]] | None = None,
        keep: dict[str, int] | None = None,
    ) -> None:
        self.dut = dut
        self.fields = fields
        self.keep = keep or {}
        self.derived = derived or no_derived
        self.prng = Prng(0x5EED)

    def zeros(self) -> dict[str, int]:
        """Devolve as entradas todas em zero."""
        return dict.fromkeys(self.fields, 0)

    def random_inputs(self) -> dict[str, int]:
        """Devolve um vetor aleatório (reprodutível) para os campos."""
        return {
            name: self.prng.getrandbits(width)
            for name, width in self.fields.items()
        }

    async def step(
        self, values: dict[str, int], controls: tuple[int, int, int]
    ) -> None:
        """Aplica entradas e controles e avança uma borda de clock.

        Os controles vêm como (en, flush, rst).

        Parameters
        ----------
        values : dict[str, int]
            Valor de cada entrada de dados.
        controls : tuple[int, int, int]
            Controles (en, flush, rst).
        """
        enable, flush, reset = controls
        self.dut.i_en.value = enable
        self.dut.i_flush.value = flush
        self.dut.i_rst.value = reset
        for name, value in values.items():
            getattr(self.dut, f"i_{name}").value = value
        await RisingEdge(self.dut.i_clk)
        await Timer(1, unit="ns")

    def expect(self, values: dict[str, int], message: str) -> None:
        """Confere todas as saídas contra as entradas capturadas.

        Parameters
        ----------
        values : dict[str, int]
            Entradas capturadas.
        message : str
            Prefixo da mensagem de erro.
        """
        expected = {**values, **self.derived(values)}
        for name, want in expected.items():
            got = int(getattr(self.dut, f"o_{name}").value)
            check_equal(got, want, f"{message}: o_{name}")

    def expect_clear(
        self, message: str, kept: dict[str, int] | None = None
    ) -> None:
        """Confere os controles em zero e os dados como estavam.

        `kept` traz os valores que os campos de dados devem ter; sem ele
        os campos de dados não são conferidos (o simulador pode trazer
        o conteúdo de um teste anterior).

        Parameters
        ----------
        message : str
            Prefixo da mensagem de erro.
        kept : dict[str, int] or None
            Valores esperados nos campos de dados.
        """
        if kept is not None:
            kept = {**kept, **self.derived(kept)}
        names = set(self.fields) | set(self.derived(self.zeros()))
        for name in names:
            mask = self.keep.get(name, 0)
            if mask and kept is None:
                continue
            got = int(getattr(self.dut, f"o_{name}").value)
            want = (kept or {}).get(name, 0) & mask
            check_equal(got, want, f"{message}: o_{name}")


async def start(reg: StageRegister) -> None:
    """Liga o clock e aplica reset por dois ciclos.

    Parameters
    ----------
    reg : StageRegister
        Registrador sob teste.
    """
    cocotb.start_soon(Clock(reg.dut.i_clk, 10, unit="ns").start())
    for _ in range(2):
        await reg.step(reg.zeros(), (0, 0, 1))
    reg.expect_clear("depois do reset")


async def check_capture(reg: StageRegister) -> dict[str, int]:
    """Confere que, com i_en alto, cada borda captura o vetor aplicado.

    Parameters
    ----------
    reg : StageRegister
        Registrador sob teste.

    Returns
    -------
    dict[str, int]
        Último vetor capturado.
    """
    values = reg.zeros()
    for index in range(32):
        values = reg.random_inputs()
        await reg.step(values, (1, 0, 0))
        reg.expect(values, f"captura {index}")
    return values


async def check_hold(reg: StageRegister, held: dict[str, int]) -> None:
    """Confere que, com i_en baixo, o último vetor é mantido.

    Parameters
    ----------
    reg : StageRegister
        Registrador sob teste.
    held : dict[str, int]
        Último vetor capturado.
    """
    for index in range(4):
        await reg.step(reg.random_inputs(), (0, 0, 0))
        reg.expect(held, f"stall {index}")


async def check_clears(reg: StageRegister) -> None:
    """Flush e reset limpam os controles, com prioridade sobre captura.

    Os campos de dados só seguem a habilitação: capturam a entrada
    quando i_en está alto, mesmo com flush ou reset, e senão mantêm.

    Parameters
    ----------
    reg : StageRegister
        Registrador sob teste.
    """
    for controls in ((1, 1, 0), (0, 1, 0), (1, 0, 1), (0, 0, 1)):
        before = reg.random_inputs()
        await reg.step(before, (1, 0, 0))
        applied = reg.random_inputs()
        await reg.step(applied, controls)
        kept = applied if controls[0] else before
        reg.expect_clear(f"limpeza {controls}", kept)


async def check_stage_register(reg: StageRegister) -> None:
    """Executa o contrato completo do registrador de estágio.

    Parameters
    ----------
    reg : StageRegister
        Registrador sob teste.
    """
    await start(reg)
    held = await check_capture(reg)
    await check_hold(reg, held)
    await check_clears(reg)
    values = reg.random_inputs()
    await reg.step(values, (1, 0, 0))
    reg.expect(values, "captura depois da limpeza")
