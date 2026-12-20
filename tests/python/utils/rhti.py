"""Confere os sinais da RHTI (porta ``o_rhti``) contra o RVFI.

O ``RhtiMonitor`` amostra ``o_trace`` e ``o_rhti`` na borda de descida
de cada ciclo e refaz, do registro RVFI, o que a RHTI tem de dizer: o
tipo da instrução sai da própria codificação e do ``pc`` seguinte. Ele
precisa do núcleo com ``rvfi_trace`` verdadeiro e ``DBG_TRACE`` ligado.
"""

import os
from collections.abc import Callable
from typing import Any, NamedTuple

import cocotb
from cocotb.task import Task
from cocotb.triggers import FallingEdge

from tests.python.unittests.checks import check_equal, check_true

# Valores de itype da RHTI 1.0.
OTHER, EXCEPTION, INTERRUPT, TRAP_RETURN = 0, 1, 2, 3
NOT_TAKEN, TAKEN = 4, 5
UNINFERABLE_CALL, INFERABLE_CALL = 8, 9
UNINFERABLE_JUMP, INFERABLE_JUMP = 10, 11
SWAP, RETURN, OTHER_UNINFERABLE, OTHER_INFERABLE = 12, 13, 14, 15
SEQUENTIAL_TYPES = (
    UNINFERABLE_CALL,
    UNINFERABLE_JUMP,
    SWAP,
    OTHER_UNINFERABLE,
)
# dtype do load e do store de uma instrução de vários acessos.
MULTI = (2, 3)
LINKS = (1, 5)
TRAP_RETURNS = (0x30200073, 0x10200073, 0x70200073)
# Opcodes de 32 bits.
BRANCH, JALR, JAL, LUI, AUIPC = 0x63, 0x67, 0x6F, 0x37, 0x17
# Os dois bits baixos de uma instrução de 32 bits.
WIDE = 3
# funct3 das instruções de 16 bits.
C_JAL, C_LUI, C_REGISTER, C_J, C_ZCM, C_BRANCHES = 1, 3, 4, 5, 5, 6
# Bits 15:8 de cm.popretz e cm.popret; bits 15:10 de cm.jt e cm.jalt; o
# primeiro índice de tabela que é cm.jalt.
POPRETS = (0xBC, 0xBE)
TABLE_JUMP = 0b101000
FIRST_LINKING = 32
SP = 2
# Bytes de uma palavra, o maior acesso de uma micro-operação.
WORD_BYTES = 4


class Kind(NamedTuple):
    """O que a RHTI informa de uma instrução.

    Parameters
    ----------
    itype : int
        Tipo da instrução.
    upper : int
        Destino de um ``lui`` ou ``auipc``, ou ``-1``.
    base : int
        Base de um salto por registrador, ou ``-1``.
    """

    itype: int = OTHER
    upper: int = -1
    base: int = -1


def _direct_type(rd: int) -> int:
    """Classifica um salto com o destino no binário."""
    if rd in LINKS:
        return INFERABLE_CALL
    return INFERABLE_JUMP if rd == 0 else OTHER_INFERABLE


def _register_type(rd: int, rs1: int) -> int:
    """Classifica um salto por registrador."""
    if rd in LINKS:
        swap = rs1 in LINKS and rs1 != rd
        return SWAP if swap else UNINFERABLE_CALL
    other = UNINFERABLE_JUMP if rd == 0 else OTHER_UNINFERABLE
    return RETURN if rs1 in LINKS else other


def _branch_type(taken: bool) -> Kind:
    """Classifica um desvio condicional."""
    return Kind(TAKEN if taken else NOT_TAKEN)


def _quadrant_one(insn: int, taken: bool) -> Kind:
    """Classifica o quadrante 1 das instruções de 16 bits."""
    funct3, rd = insn >> 13, (insn >> 7) & 31
    if funct3 in (C_JAL, C_J):
        return Kind(_direct_type(int(funct3 == C_JAL)))
    if funct3 >= C_BRANCHES:
        return _branch_type(taken)
    upper = funct3 == C_LUI and rd not in (0, SP)
    return Kind(upper=rd if upper else -1)


def _zcm(insn: int) -> Kind:
    """Classifica os saltos do Zcmp e do Zcmt."""
    if insn >> 8 in POPRETS:
        return Kind(RETURN)
    if insn >> 10 == TABLE_JUMP:
        linking = (insn >> 2) & 0xFF >= FIRST_LINKING
        return Kind(_direct_type(int(linking)))
    return Kind()


def _quadrant_two(insn: int) -> Kind:
    """Classifica o quadrante 2 das instruções de 16 bits."""
    funct3, rs1 = insn >> 13, (insn >> 7) & 31
    if funct3 == C_ZCM:
        return _zcm(insn)
    if funct3 != C_REGISTER or (insn >> 2) & 31 or not rs1:
        return Kind()
    return Kind(_register_type((insn >> 12) & 1, rs1), base=rs1)


def _jalr(insn: int) -> Kind:
    """Classifica um ``jalr``; com base ``x0`` o destino é conhecido."""
    rd, rs1 = (insn >> 7) & 31, (insn >> 15) & 31
    if not rs1:
        return Kind(_direct_type(rd))
    return Kind(_register_type(rd, rs1), base=rs1)


def _wide(insn: int, taken: bool) -> Kind:
    """Classifica uma instrução de 32 bits."""
    opcode, rd = insn & 0x7F, (insn >> 7) & 31
    if insn in TRAP_RETURNS:
        return Kind(TRAP_RETURN)
    if opcode == BRANCH:
        return _branch_type(taken)
    if opcode == JAL:
        return Kind(_direct_type(rd))
    if opcode == JALR:
        return _jalr(insn)
    return Kind(upper=rd if opcode in (LUI, AUIPC) else -1)


def classify(insn: int, taken: bool) -> Kind:
    """Classifica uma instrução retirada.

    Parameters
    ----------
    insn : int
        A palavra, como o RVFI a entrega.
    taken : bool
        O fluxo não seguiu para a instrução adjacente.

    Returns
    -------
    Kind
        O tipo e os registradores do salto inferível em sequência.
    """
    quadrant = insn & WIDE
    if quadrant == WIDE:
        return _wide(insn, taken)
    if quadrant == 1:
        return _quadrant_one(insn, taken)
    return _quadrant_two(insn) if quadrant == C_REGISTER // 2 else Kind()


def watch(dut: Any, sample: Callable[[], None]) -> Task[None]:
    """Chama ``sample`` em cada borda de descida fora do reset.

    Parameters
    ----------
    dut : Any
        Núcleo sob teste.
    sample : Callable
        O que amostrar.

    Returns
    -------
    Task
        A tarefa, que ``cancel`` encerra.
    """

    async def run() -> None:
        while True:
            await FallingEdge(dut.i_clk)
            if str(dut.i_rst.value) == "0":
                sample()

    return cocotb.start_soon(run())


def monitor_if_enabled(dut: Any) -> Callable[[], None]:
    """Liga a conferência da RHTI contra o RVFI, com ``CHECK_RHTI``.

    Parameters
    ----------
    dut : Any
        Núcleo sob teste.

    Returns
    -------
    Callable
        Encerra a conferência no fim do programa.
    """
    if os.environ.get("CHECK_RHTI") != "1":
        return lambda: None
    return RhtiMonitor(dut).stop


def read(record: Any, *names: str) -> tuple[int, ...]:
    """Lê campos de um registro.

    Parameters
    ----------
    record : Any
        Porta ou sinal do tipo record.
    *names : str
        Nomes dos campos.

    Returns
    -------
    tuple[int, ...]
        Os valores, na ordem pedida.
    """
    return tuple(int(getattr(record, name).value) for name in names)


def _pair_half(
    daddr: int, address: int, value: int, where: str
) -> tuple[int, int, int]:
    """Separa do par da Zilsd a palavra que a RHTI entrega na retirada.

    A retirada traz os 8 bytes, e a RHTI, no mesmo ciclo, só o acesso da
    última micro-operação.
    """
    half = daddr - address
    check_true(half in (0, WORD_BYTES), f"acesso fora do par {where}")
    word = (value >> (8 * half)) & ((1 << (8 * WORD_BYTES)) - 1)
    return daddr, WORD_BYTES, word


class RhtiMonitor:
    """Compara a RHTI com o RVFI enquanto o núcleo roda.

    Parameters
    ----------
    dut : Any
        Núcleo sob teste, com ``rvfi_trace`` verdadeiro e ``DBG_TRACE``.
    """

    def __init__(self, dut: Any) -> None:
        self.dut = dut
        self.counts = dict.fromkeys(
            ("retired", "exceptions", "interrupts", "accesses"), 0
        )
        # Registrador que o lui ou auipc retirado por último escreveu.
        self._upper = -1
        # Houve um trap e nenhum registro saiu depois dele.
        self._trapped = False
        # iaddr dos acessos do Zcmp que esperam a retirada.
        self._pending: list[int] = []
        self.task = watch(dut, self._sample)

    def _sample(self) -> None:
        """Confere um ciclo."""
        trace = self.dut.o_trace
        if str(trace.valid.value) == "1":
            self._retirement(trace)
        elif str(trace.trap.value) == "1":
            self._exception(trace)
        else:
            self._quiet()

    def _retirement(self, trace: Any) -> None:
        """Confere o registro de uma instrução retirada."""
        rhti = self.dut.o_rhti
        pc, after, insn, mode = read(
            trace, "pc_rdata", "pc_wdata", "insn", "mode"
        )
        size = 4 if insn & WIDE == WIDE else 2
        kind = classify(insn, after != pc + size)
        where = f"em {pc:#x} ({insn:#010x})"
        check_equal(
            read(rhti, "iretire", "iaddr", "ilastsize", "priv"),
            (1, pc, size // 4, mode),
            f"iretire, iaddr, ilastsize e priv {where}",
        )
        itype = read(rhti, "itype")[0]
        # Um desvio para a instrução adjacente não se distingue pelo pc.
        expected = kind.itype
        if (expected, itype) == (NOT_TAKEN, TAKEN):
            expected = TAKEN
        check_equal(itype, expected, f"itype {where}")
        sequential = itype in SEQUENTIAL_TYPES and kind.base == self._upper
        check_equal(read(rhti, "sijump")[0], sequential, f"sijump {where}")
        self._marked(trace, where)
        check_true(
            all(address == pc for address in self._pending),
            f"acesso antecipado de outra instrução {where}",
        )
        self._pending = []
        self._upper = kind.upper if kind.upper > 0 else -1
        self.counts["retired"] += 1
        self._access(trace, where)

    def _exception(self, trace: Any) -> None:
        """Confere o registro de uma exceção."""
        pc, mode = read(trace, "pc_rdata", "mode")
        where = f"na exceção em {pc:#x}"
        check_equal(
            read(self.dut.o_rhti, "iretire", "itype", "iaddr", "priv"),
            (0, EXCEPTION, pc, mode),
            f"iretire, itype, iaddr e priv {where}",
        )
        self._marked(trace, where)
        self._forget()
        self._pending = []
        self.counts["exceptions"] += 1

    def _forget(self) -> None:
        """Anota um trap, que quebra a sequência."""
        self._upper = -1
        self._trapped = True

    def _marked(self, trace: Any, where: str) -> None:
        """Confere a primeira instrução do tratador de um trap."""
        if read(trace, "intr")[0]:
            check_true(self._trapped, f"intr sem trap na RHTI {where}")
        self._trapped = False

    def _quiet(self) -> None:
        """Confere um ciclo sem registro RVFI."""
        iretire, itype, address = read(
            self.dut.o_rhti, "iretire", "itype", "iaddr"
        )
        check_equal(iretire, 0, "iretire sem RVFI")
        check_true(itype in (OTHER, INTERRUPT), f"itype {itype} sem RVFI")
        data = self.dut.o_rhti_data
        if str(data.dretire.value) == "1":
            dtype = read(data, "dtype")[0]
            check_true(dtype in MULTI, f"dtype {dtype} sem retirada")
            self._pending.append(address)
        if itype == INTERRUPT:
            self._forget()
            self.counts["interrupts"] += 1

    def _access(self, trace: Any, where: str) -> None:
        """Confere o acesso a dados de um load ou store."""
        read_mask, write_mask = read(trace, "mem_rmask", "mem_wmask")
        mask = read_mask or write_mask
        data = self.dut.o_rhti_data
        if not mask or str(data.dretire.value) != "1":
            return
        address, word = read(
            trace, "mem_addr", "mem_rdata" if read_mask else "mem_wdata"
        )
        # A máscara é relativa à palavra, ou a mem_addr quando o acesso
        # cruza a palavra.
        low = (mask & -mask).bit_length() - 1
        width = mask.bit_count()
        daddr, dsize, found = read(data, "daddr", "dsize", "data")
        value = (word >> (8 * low)) & ((1 << (8 * width)) - 1)
        if width > WORD_BYTES:
            address, width, value = _pair_half(daddr, address, value, where)
        check_equal(
            (daddr, 1 << dsize, found & ((1 << (8 * width)) - 1)),
            (address, width, value),
            f"daddr, dsize e data {where}",
        )
        self.counts["accesses"] += 1

    def stop(self) -> None:
        """Encerra a comparação, que tem de ter visto o programa."""
        self.task.cancel()
        cocotb.log.info("RHTI: %s", self.counts)
        check_true(self.counts["retired"] > 0, "nenhuma instrução retirada")
