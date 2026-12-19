"""Depurador de teste: dirige a interface do Debug Module do núcleo.

O roteiro de um teste é um gerador que avança um ciclo de clock a cada
``yield``. O ``run_program`` do harness o chama uma vez por ciclo, já
com os modelos de memória assentados.
"""

from collections.abc import Callable, Generator

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.illegal_instruction import csrrs, csrrw
from tests.python.unittests.dut import Dut

type Script = Generator[None]
type Value[T] = Generator[None, None, T]

DCSR = 0x7B0
DPC = 0x7B1
DSCRATCH0 = 0x7B2
DSCRATCH1 = 0x7B3
DDATA0 = 0x7B4
DCSR_EBREAKM = 1 << 15
DCSR_EBREAKU = 1 << 12
DCSR_STEP = 1 << 2
CAUSE_EBREAK = 1
CAUSE_HALTREQ = 3
CAUSE_STEP = 4
CAUSE_RESETHALT = 5
EBREAK = 0x00100073
DRET = 0x7B200073
ECALL = 0x00000073
# Registrador usado como área de trabalho nos acessos a CSR.
SCRATCH_REG = 8
LIMIT = 8000
INPUTS = (
    "i_dbg_haltreq",
    "i_dbg_resumereq",
    "i_dbg_resethaltreq",
    "i_dbg_ackhavereset",
    "i_dbg_instr_valid",
    "i_dbg_instr",
    "i_dbg_data",
)


def cause_of(dcsr: int) -> int:
    """Devolve o campo cause de um valor de dcsr.

    Parameters
    ----------
    dcsr : int
        Valor lido de dcsr.

    Returns
    -------
    int
        A causa, de 0 a 7.
    """
    return (dcsr >> 6) & 7


def bit(dut: Dut, name: str) -> int:
    """Lê uma porta de um bit.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    name : str
        Nome da porta.

    Returns
    -------
    int
        0 ou 1.
    """
    return int(getattr(dut, name).value)


class Debugger:
    """Roteiro de depuração executado junto do programa.

    Parameters
    ----------
    dut : Dut
        Módulo sob teste.
    script : callable
        Recebe o depurador e devolve o gerador do roteiro.
    """

    def __init__(self, dut: Dut, script: Callable[[Debugger], Script]) -> None:
        self.dut = dut
        self.finished = False
        # Instruções retiradas desde o começo, contadas por o_retire.
        self.retired = 0
        for name in INPUTS:
            getattr(dut, name).value = 0
        self.script = script(self)

    def __call__(self, dut: Dut) -> None:
        """Avança o roteiro um ciclo.

        Parameters
        ----------
        dut : Dut
            Módulo sob teste.
        """
        if bit(dut, "i_rst") == 0 and bit(dut, "o_retire"):
            self.retired += 1
        if not self.finished:
            try:
                next(self.script)
            except StopIteration:
                self.finished = True

    def wait(self, cycles: int) -> Script:
        """Espera alguns ciclos.

        Parameters
        ----------
        cycles : int
            Quantidade de ciclos.

        Yields
        ------
        None
            Uma vez por ciclo.
        """
        for _ in range(cycles):
            yield

    def until(self, port: str) -> Script:
        """Espera a porta valer 1.

        Parameters
        ----------
        port : str
            Nome da porta.

        Yields
        ------
        None
            Uma vez por ciclo.
        """
        for _ in range(LIMIT):
            if bit(self.dut, port):
                return
            yield
        check_true(False, f"{port} never rose")

    def halt(self) -> Script:
        """Para o hart com haltreq.

        Yields
        ------
        None
            Uma vez por ciclo.
        """
        self.dut.i_dbg_haltreq.value = 1
        yield
        yield from self.until("o_dbg_halted")
        self.dut.i_dbg_haltreq.value = 0
        yield
        yield

    def resume(self) -> Script:
        """Retoma o hart com resumereq e espera o resumeack.

        Yields
        ------
        None
            Uma vez por ciclo.
        """
        self.dut.i_dbg_resumereq.value = 1
        yield
        yield from self.until("o_dbg_resumeack")
        self.dut.i_dbg_resumereq.value = 0

    def execute(self, instr: int) -> Value[tuple[bool, int | None]]:
        """Executa uma instrução no modo de depuração.

        Parameters
        ----------
        instr : int
            Palavra da instrução.

        Yields
        ------
        None
            Uma vez por ciclo.

        Returns
        -------
        tuple of (bool, int or None)
            Se terminou em erro, e o valor escrito em 0x7B4, quando há
            escrita.
        """
        check_equal(bit(self.dut, "o_dbg_halted"), 1, "not halted")
        self.dut.i_dbg_instr.value = instr
        self.dut.i_dbg_instr_valid.value = 1
        yield
        self.dut.i_dbg_instr_valid.value = 0
        written = None
        for _ in range(LIMIT):
            if bit(self.dut, "o_dbg_data_we"):
                written = int(self.dut.o_dbg_data.value)
            if bit(self.dut, "o_dbg_instr_done"):
                return bool(bit(self.dut, "o_dbg_instr_err")), written
            yield
        check_true(False, f"instruction {instr:08x} never finished")
        return True, None

    def ok(self, instr: int) -> Value[int | None]:
        """Executa uma instrução que não pode falhar.

        Parameters
        ----------
        instr : int
            Palavra da instrução.

        Yields
        ------
        None
            Uma vez por ciclo.

        Returns
        -------
        int or None
            O valor escrito em 0x7B4, quando houve escrita.
        """
        error, written = yield from self.execute(instr)
        check_true(not error, f"instruction {instr:08x} failed")
        return written

    def read_gpr(self, index: int) -> Value[int]:
        """Lê um registrador de uso geral.

        Parameters
        ----------
        index : int
            Índice do registrador.

        Yields
        ------
        None
            Uma vez por ciclo.

        Returns
        -------
        int
            O valor.
        """
        value = yield from self.ok(csrrw(0, DDATA0, index))
        check_true(value is not None, "no data write")
        return value or 0

    def write_gpr(self, index: int, value: int) -> Script:
        """Escreve um registrador de uso geral.

        Parameters
        ----------
        index : int
            Índice do registrador.
        value : int
            Valor.

        Yields
        ------
        None
            Uma vez por ciclo.
        """
        self.dut.i_dbg_data.value = value
        yield from self.ok(csrrs(index, DDATA0, 0))

    def read_csr(self, address: int) -> Value[int]:
        """Lê um CSR, preservando o registrador de trabalho.

        Parameters
        ----------
        address : int
            Endereço do CSR.

        Yields
        ------
        None
            Uma vez por ciclo.

        Returns
        -------
        int
            O valor.
        """
        yield from self.ok(csrrw(0, DSCRATCH0, SCRATCH_REG))
        yield from self.ok(csrrs(SCRATCH_REG, address, 0))
        value = yield from self.read_gpr(SCRATCH_REG)
        yield from self.ok(csrrs(SCRATCH_REG, DSCRATCH0, 0))
        return value

    def write_csr(self, address: int, value: int) -> Script:
        """Escreve um CSR, preservando o registrador de trabalho.

        Parameters
        ----------
        address : int
            Endereço do CSR.
        value : int
            Valor.

        Yields
        ------
        None
            Uma vez por ciclo.
        """
        yield from self.ok(csrrw(0, DSCRATCH0, SCRATCH_REG))
        yield from self.write_gpr(SCRATCH_REG, value)
        yield from self.ok(csrrw(0, address, SCRATCH_REG))
        yield from self.ok(csrrs(SCRATCH_REG, DSCRATCH0, 0))

    def step(self) -> Value[int]:
        """Executa um passo (dcsr.step já ligado) e devolve o dpc.

        Yields
        ------
        None
            Uma vez por ciclo.

        Returns
        -------
        int
            O dpc depois do passo.
        """
        yield from self.resume()
        yield from self.until("o_dbg_halted")
        yield
        return (yield from self.read_csr(DPC))
