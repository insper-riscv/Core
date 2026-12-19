"""Testes do modulo.

Com o generic rvfi_trace em true, o núcleo entrega em o_trace um
registro RVFI por instrução retirada ou com exceção. Um programa
dirigido confere os campos de cada classe de instrução, e a varredura de
interrupções dos testes de CSR confere a sequência inteira em muitos
instantes.
"""

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import (
    MCAUSE,
    MEPC,
    MRET,
    MTVEC,
    NOP,
    csrrs,
    csrrw,
)
from tests.python.unittests.cores.irq_common import (
    EBREAK,
    ECALL,
    MSCRATCH,
    add,
    div,
    emit_ebreak,
    emit_ecall,
    emit_illegal,
    jal,
    jalr,
    lw,
    mul,
    run_sweep,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    b_type,
    i_type,
    jal_self,
    lui,
    s_type,
    sw,
)
from tests.python.unittests.cores.trace_check import check_stream
from tests.python.unittests.dut import Dut
from tests.python.utils.rvfi import DRAIN_CYCLES, Record, TraceRecorder

HANDLER = 0x400
ILLEGAL_WORD = 0xFFFFFFFF
VALUE = 0x12345678
MINUS_128 = 0xFFFFFF80
EBREAK_AT = 2
# Funct3 de loads e stores.
LB, LH, LBU, LHU = 0, 1, 4, 5
SB, SH = 0, 1
# (funct3, deslocamento, máscara, dado) de cada load sobre as palavras
# VALUE em DATA_BASE e MINUS_128 em DATA_BASE + 4.
LOADS = (
    (LB, 4, 0x1, 0x00000080),
    (LBU, 4, 0x1, 0x00000080),
    (LH, 2, 0xC, 0x12340000),
    (LHU, 2, 0xC, 0x12340000),
    (LB, 1, 0x2, 0x00005600),
)
# (funct3, deslocamento, máscara, dado) de cada store de VALUE. Os que
# cruzam a palavra têm a máscara a partir de mem_addr.
STORES = (
    (SB, 9, 0x2, 0x00007800),
    (SH, 14, 0xC, 0x56780000),
    (SH, 17, 0x6, 0x00567800),
    (2, 21, 0xF, VALUE),
    (SH, 27, 0x3, 0x00005678),
    (2, 34, 0xF, VALUE),
    (2, 39, 0xF, VALUE),
)
SWEEP_SEEDS = (0x1D2C3B4A, 0x0BADF00D)
SWEEP_GAPS = (8, 9, 14, 8, 22, 11, 7, 17, 10, 30, 7, 16)
FAST_GAPS = (0, 1, 2, 0, 3, 1, 0, 5)
FAULTS = (emit_ecall, emit_ebreak, emit_illegal) * 4
MIN_INTERRUPTS = 20


class Program:
    """Programa dirigido, com o endereço de cada caso por nome."""

    def __init__(self) -> None:
        self.words: list[int] = []
        self.at: dict[str, int] = {}

    def emit(self, word: int, name: str = "") -> None:
        """Anexa uma palavra e, se nomeada, guarda o endereço dela.

        Parameters
        ----------
        word : int
            Palavra da instrução.
        name : str
            Nome do caso.
        """
        if name:
            self.at[name] = 4 * len(self.words)
        self.words.append(word)


def _memory_cases(prog: Program) -> None:
    """Anexa os loads e stores dirigidos."""
    prog.emit(sw(6, 7, 0), "sw")
    prog.emit(sw(5, 7, 4))
    for index, (funct3, offset, _, _) in enumerate(LOADS):
        prog.emit(i_type(0x03, 9, funct3, 7, offset), f"load{index}")
        prog.emit(add(10, 9, 9))
    prog.emit(lw(0, 7, 0), "load_x0")
    for index, (funct3, offset, _, _) in enumerate(STORES):
        prog.emit(s_type(funct3, 7, 6, offset), f"store{index}")
    prog.emit(lw(11, 7, 21), "cross_lw")
    prog.emit(i_type(0x03, 11, LHU, 7, 27), "cross_lhu")


def _flow_cases(prog: Program) -> None:
    """Anexa multiplicação, divisão, desvios, saltos e CSR."""
    prog.emit(mul(12, 5, 6), "mul")
    prog.emit(div(13, 6, 5), "div")
    prog.emit(b_type(0, 0, 5, 8), "beq_not_taken")
    prog.emit(b_type(1, 0, 5, 8), "bne_taken")
    prog.emit(addi(10, 10, 1), "skipped")
    prog.emit(jal(1, 8), "jal")
    prog.emit(addi(10, 10, 1))
    prog.emit(lui(2, 0), "lui")
    prog.emit(addi(2, 2, 4 * (len(prog.words) + 3)))
    prog.emit(jalr(1, 2, 0), "jalr")
    prog.emit(addi(10, 10, 1))
    prog.emit(csrrw(0, MSCRATCH, 6), "csrrw")
    prog.emit(csrrs(14, MSCRATCH, 0), "csrrs")


def _trap_cases(prog: Program) -> None:
    """Anexa as exceções de EX e de MEM."""
    prog.emit(ECALL, "ecall")
    prog.emit(EBREAK, "ebreak")
    prog.emit(ILLEGAL_WORD, "illegal")
    prog.emit(lw(15, 0, 1), "mem_trap")
    # A divisão logo atrás segura o pipeline no ciclo da exceção de MEM.
    prog.emit(div(13, 6, 5), "div_behind")
    prog.emit(sw(6, 0, 2), "store_trap")
    prog.emit(mul(12, 5, 6))


def build() -> Program:
    """Monta o programa dirigido e o tratador em HANDLER.

    Returns
    -------
    Program
        O programa, com os endereços dos casos.
    """
    prog = Program()
    prog.emit(lui(7, DATA_BASE >> 12), "lui_base")
    prog.emit(addi(5, 0, HANDLER))
    prog.emit(csrrw(0, MTVEC, 5))
    prog.emit(addi(5, 0, -128), "addi_x0")
    prog.emit(lui(6, (VALUE + 0x800) >> 12))
    prog.emit(addi(6, 6, VALUE & 0xFFF), "forward")
    _memory_cases(prog)
    _flow_cases(prog)
    _trap_cases(prog)
    prog.emit(addi(16, 0, 1))
    prog.emit(sw(16, 7, DONE_ADDR - DATA_BASE), "done")
    prog.emit(jal_self())
    prog.words += [NOP] * (HANDLER // 4 - len(prog.words))
    prog.at["handler"] = HANDLER
    prog.emit(csrrs(30, MEPC, 0))
    prog.emit(csrrs(31, MCAUSE, 0))
    prog.emit(addi(30, 30, 4))
    prog.emit(csrrw(0, MEPC, 30))
    prog.emit(MRET, "mret")
    return prog


def _by_pc(records: list[Record]) -> dict[int, Record]:
    """Indexa os registros de fora do tratador pelo ``pc``."""
    found: dict[int, Record] = {}
    for record in records:
        if record["pc_rdata"] < HANDLER:
            found.setdefault(record["pc_rdata"], record)
    return found


def _check_fields(record: Record, expected: Record, name: str) -> None:
    """Confere os campos esperados de um registro."""
    for field, value in expected.items():
        check_equal(record[field], value, f"{name}.{field}")


def _check_memory(seen: dict[int, Record], at: dict[str, int]) -> None:
    """Confere máscaras, dados e endereços dos loads e stores."""
    for index, (_, offset, mask, data) in enumerate(LOADS):
        expected = {
            "mem_addr": DATA_BASE + offset,
            "mem_rmask": mask,
            "mem_wmask": 0,
            "mem_rdata": data,
            "rs2_addr": 0,
            "rs2_rdata": 0,
        }
        _check_fields(seen[at[f"load{index}"]], expected, f"load{index}")
    for index, (_, offset, mask, data) in enumerate(STORES):
        expected = {
            "mem_addr": DATA_BASE + offset,
            "mem_wmask": mask,
            "mem_rmask": 0,
            "mem_wdata": data,
            "rd_addr": 0,
            "rs1_addr": 7,
            "rs2_addr": 6,
        }
        _check_fields(seen[at[f"store{index}"]], expected, f"store{index}")
    cross = {"mem_rmask": 0xF, "mem_rdata": VALUE, "rd_wdata": VALUE}
    _check_fields(seen[at["cross_lw"]], cross, "cross_lw")
    half = {"mem_rmask": 0x3, "mem_rdata": 0x5678, "rd_wdata": 0x5678}
    _check_fields(seen[at["cross_lhu"]], half, "cross_lhu")
    x0 = {"rd_addr": 0, "rd_wdata": 0, "mem_rmask": 0xF, "mem_rdata": VALUE}
    _check_fields(seen[at["load_x0"]], x0, "load_x0")


def _check_flow(seen: dict[int, Record], at: dict[str, int]) -> None:
    """Confere os registradores lidos e o ``pc`` seguinte."""
    no_source = {"rs1_addr": 0, "rs2_addr": 0, "rs1_rdata": 0}
    _check_fields(seen[at["lui_base"]], no_source | {"rd_addr": 7}, "lui")
    imm = {"rs1_addr": 0, "rs2_addr": 0, "rd_wdata": MINUS_128}
    _check_fields(seen[at["addi_x0"]], imm, "addi_x0")
    _check_fields(seen[at["forward"]], {"rd_wdata": VALUE}, "forward")
    for name, step in (("beq_not_taken", 4), ("bne_taken", 8), ("jal", 8)):
        check_equal(seen[at[name]]["pc_wdata"], at[name] + step, name)
    check_equal(seen[at["jalr"]]["pc_wdata"], at["jalr"] + 8, "jalr")
    check_true(at["skipped"] not in seen, "a instrução pulada foi retirada")
    csr = {"rs1_addr": 6, "rs2_addr": 0, "rd_addr": 0, "rs1_rdata": VALUE}
    _check_fields(seen[at["csrrw"]], csr, "csrrw")
    _check_fields(seen[at["csrrs"]], {"rd_wdata": VALUE}, "csrrs")


def _check_traps(records: list[Record], at: dict[str, int]) -> None:
    """Confere os registros de exceção e a entrada no tratador."""
    traps = [i for i, record in enumerate(records) if record["trap"]]
    names = ("ecall", "ebreak", "illegal", "mem_trap", "store_trap")
    check_equal(
        [records[i]["pc_rdata"] for i in traps],
        [at[name] for name in names],
        "exceções",
    )
    zero = ("valid", "halt", "rs1_addr", "rs2_addr", "rd_addr", "rd_wdata")
    memory = ("mem_addr", "mem_rmask", "mem_wmask", "mem_wdata")
    for index in traps:
        record = records[index]
        _check_fields(record, dict.fromkeys(zero + memory, 0), "trap")
        check_equal(record["pc_wdata"], HANDLER, "vetor do trap")
        entry = records[index + 1]
        check_equal(entry["pc_rdata"], HANDLER, "tratador")
        check_equal(entry["intr"], 1, "intr na entrada do tratador")
    check_equal(records[traps[EBREAK_AT - 1]]["insn"], EBREAK, "ebreak")
    entries = sum(record["intr"] for record in records)
    check_equal(entries, len(names), "marcas intr")
    for record in records:
        if record["pc_rdata"] == at["mret"]:
            check_true(record["pc_wdata"] < HANDLER, "mret volta ao programa")


@cocotb.test()
async def test_directed_program(dut: Dut) -> None:
    """Verifica os campos do registro de cada classe de instrução."""
    prog = build()
    recorder = TraceRecorder(dut)
    await run_program(
        dut,
        prog.words,
        max_cycles=2000,
        boot_fetch=True,
        drain=DRAIN_CYCLES,
    )
    records = recorder.stop()
    check_stream(records, recorder.counts)
    seen = _by_pc(records)
    check_true(prog.at["done"] in seen, "o programa não chegou ao fim")
    for name, pc in prog.at.items():
        if name not in {"skipped", "handler", "mret"}:
            check_equal(seen[pc]["insn"], prog.words[pc // 4], name)
    _check_memory(seen, prog.at)
    _check_flow(seen, prog.at)
    _check_traps(records, prog.at)


@cocotb.test()
async def test_interrupts_and_exceptions(dut: Dut) -> None:
    """Verifica a sequência com interrupções em muitos instantes.

    Cada semente sorteia um programa com multiplicação, divisão, acesso
    desalinhado, CSR, desvios, saltos e exceções, sob uma linha de timer
    que sobe em intervalos variados.
    """
    for seed, gaps in zip(SWEEP_SEEDS, (SWEEP_GAPS, FAST_GAPS), strict=True):
        recorder = TraceRecorder(dut)
        await run_sweep(dut, 0, seed, gaps, extra=FAULTS, drain=DRAIN_CYCLES)
        records = recorder.stop()
        checker = check_stream(records, recorder.counts)
        check_true(
            len(checker.interrupts) >= MIN_INTERRUPTS,
            f"só {len(checker.interrupts)} interrupções",
        )
