"""Testes do modulo.

O gravador do testbench escreve um arquivo de texto com uma linha por
instrução retirada ou com exceção, no formato que o
``riscv-tools trace-compare --hw-format rvfi`` lê.
"""

import tempfile
from pathlib import Path

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.sdram_stall import (
    addi,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.dut import Dut
from tests.python.utils.rvfi import (
    DRAIN_CYCLES,
    HEX_DIGITS,
    ORDER_DIGITS,
    TraceRecorder,
    write_trace,
)

# A linha de exemplo do TRACE.md: addi x1, x0, 5 no endereço 0.
EXAMPLE = (
    "0000000000000000 1 00500093 0 0 0 3 1 00 00 00000000 00000000 "
    "01 00000005 00000000 00000004 00000000 0 0 00000000 00000000"
)
ILLEGAL_WORD = 0xFFFFFFFF
COLUMNS = 21
TRAP_COLUMN, VALID_COLUMN = 3, 1


@cocotb.test()
async def test_trace_file(dut: Dut) -> None:
    """Verifica o arquivo gravado de um programa com uma exceção."""
    program = [
        addi(1, 0, 5),
        lui(7, DATA_BASE >> 12),
        sw(1, 7, 0),
        ILLEGAL_WORD,
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    recorder = TraceRecorder(dut)
    await run_program(
        dut, program, max_cycles=400, boot_fetch=True, drain=DRAIN_CYCLES
    )
    records = recorder.stop()
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "hw.trace"
        write_trace(path, records)
        text = path.read_text(encoding="utf-8")

    check_true(text.endswith("\n"), "a última linha não terminou")
    lines = text.splitlines()
    check_equal(len(lines), len(records), "uma linha por registro")
    check_equal(lines[0], EXAMPLE, "linha de exemplo do TRACE.md")
    widths = [ORDER_DIGITS, *HEX_DIGITS]
    for order, line in enumerate(lines):
        columns = line.split(" ")
        check_equal(len(columns), COLUMNS, f"colunas da linha {order}")
        check_equal([len(c) for c in columns], widths, f"linha {order}")
        check_equal(int(columns[0], 16), order, "coluna order")
        check_equal(line, line.lower(), "hexadecimal em minúsculas")
    traps = [
        line.split() for line in lines if line.split()[TRAP_COLUMN] == "1"
    ]
    check_equal(len(traps), 1, "uma linha de exceção")
    check_equal(traps[0][VALID_COLUMN], "0", "a exceção sai sem valid")
