"""Confere a sequência de registros de trace só com o próprio trace.

Três modelos refeitos a partir dos registros têm de concordar com o que
o núcleo diz em cada instrução: o encadeamento de ``pc``, o banco de
registradores (os valores lidos são os últimos escritos, o que cobre o
adiantamento) e os bytes da memória (um load vê o último store).
"""

from tests.python.unittests.checks import check_equal, check_true
from tests.python.utils.rvfi import Record

WORD_BYTES = 4
# Instruções retiradas em EX que ainda podem não ter chegado a WB.
MAX_IN_FLIGHT = 2


def _access(mask: int, data: int, addr: int) -> dict[int, int]:
    """Traduz máscara e dado de um registro em bytes por endereço.

    Uma máscara cujo menor bit é a posição de ``mem_addr`` na palavra é
    relativa à palavra; um acesso que cruza a palavra tem a máscara
    relativa a ``mem_addr``.

    Parameters
    ----------
    mask : int
        ``mem_rmask`` ou ``mem_wmask``.
    data : int
        ``mem_rdata`` ou ``mem_wdata``.
    addr : int
        ``mem_addr``.

    Returns
    -------
    dict[int, int]
        Byte de cada endereço acessado.
    """
    low = (mask & -mask).bit_length() - 1
    check_true(
        low in {0, addr % WORD_BYTES}, f"máscara {mask:#x} em {addr:#x}"
    )
    base = addr - low
    return {
        base + lane: (data >> (8 * lane)) & 0xFF
        for lane in range(WORD_BYTES)
        if mask >> lane & 1
    }


class StreamChecker:
    """Modelos refeitos a partir dos registros.

    Parameters
    ----------
    handlers : bool
        Verdadeiro se um trap redireciona para um tratador (com Zicsr).
    """

    def __init__(self, handlers: bool) -> None:
        self.handlers = handlers
        self.regs = [0] * 32
        self.memory: dict[int, int] = {}
        self.previous: Record | None = None
        self.interrupts: list[int] = []

    def _flow(self, record: Record) -> None:
        """Confere o ``pc`` e o ``intr`` contra o registro anterior."""
        last = self.previous
        if last is None:
            check_equal(record["intr"], 0, "intr na primeira instrução")
            return
        jumped = last["pc_wdata"] != record["pc_rdata"]
        where = f"depois de {last['pc_rdata']:#x} veio {record['pc_rdata']:#x}"
        if not self.handlers:
            check_true(not jumped, where)
            check_equal(record["intr"], 0, f"intr sem Zicsr, {where}")
            return
        if jumped:
            check_equal(last["trap"], 0, where)
            check_equal(record["intr"], 1, where)
            self.interrupts.append(last["pc_wdata"])
        else:
            check_equal(record["intr"], last["trap"], f"intr, {where}")

    def _registers(self, record: Record) -> None:
        """Confere os fontes lidos e aplica a escrita no destino."""
        pc = record["pc_rdata"]
        for name in ("rs1", "rs2"):
            index = record[f"{name}_addr"]
            expected = self.regs[index] if index else 0
            check_equal(
                record[f"{name}_rdata"], expected, f"{name} em {pc:#x}"
            )
        if record["rd_addr"]:
            self.regs[record["rd_addr"]] = record["rd_wdata"]
        else:
            check_equal(record["rd_wdata"], 0, f"rd_wdata sem rd em {pc:#x}")

    def _data(self, record: Record) -> None:
        """Confere os bytes lidos e aplica os escritos."""
        pc, addr = record["pc_rdata"], record["mem_addr"]
        rmask, wmask = record["mem_rmask"], record["mem_wmask"]
        check_true(not (rmask and wmask), f"leitura e escrita em {pc:#x}")
        if wmask:
            self.memory.update(_access(wmask, record["mem_wdata"], addr))
        elif rmask:
            read = _access(rmask, record["mem_rdata"], addr)
            for byte_addr, value in read.items():
                expected = self.memory.get(byte_addr, value)
                check_equal(value, expected, f"load em {pc:#x}")
        else:
            check_equal(addr, 0, f"mem_addr sem acesso em {pc:#x}")

    def feed(self, record: Record) -> None:
        """Confere um registro e o soma aos modelos.

        Parameters
        ----------
        record : dict[str, int]
            Registro amostrado da porta.
        """
        check_equal(record["valid"] + record["trap"], 1, "valid e trap")
        check_equal((record["mode"], record["ixl"]), (3, 1), "mode e ixl")
        self._flow(record)
        if record["valid"]:
            self._registers(record)
            self._data(record)
        self.previous = record


def check_stream(
    records: list[Record],
    counts: dict[str, int],
    handlers: bool = True,
) -> StreamChecker:
    """Confere a sequência inteira e a contagem contra o pipeline.

    Parameters
    ----------
    records : list[dict[str, int]]
        Registros na ordem de retirada.
    counts : dict[str, int]
        Pulsos de controle contados durante a execução.
    handlers : bool
        Verdadeiro se um trap redireciona para um tratador.

    Returns
    -------
    StreamChecker
        Os modelos ao fim da sequência.
    """
    checker = StreamChecker(handlers)
    for record in records:
        checker.feed(record)
    traps = sum(record["trap"] for record in records)
    mem_traps = counts["mem_trap_take"]
    check_equal(traps, mem_traps + counts["ex_trace_trap"], "traps")
    # o_retire pulsa também para a instrução que depois gera a exceção
    # em MEM, e o laço final ainda tem instruções no pipeline.
    in_flight = counts["o_retire"] - (len(records) - traps) - mem_traps
    check_true(
        0 <= in_flight <= MAX_IN_FLIGHT,
        f"{in_flight} retiradas sem registro",
    )
    return checker
