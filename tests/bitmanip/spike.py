#!/usr/bin/env python3
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Compara o modelo de referência de bits com o montador e com o Spike.

Os testes do núcleo comparam o hardware com
tests/python/utils/bitmanip.py. Este script confere esse modelo contra
duas referências externas: a codificação de cada mnemônico pelo montador
do toolchain e o resultado de cada instrução no Spike, por um programa
que se confere sozinho e termina pelo tohost do HTIF.

Precisa do toolchain riscv32-unknown-elf e do Spike (variável SPIKE),
como na imagem ci-elf, e da raiz do repositório em PYTHONPATH (o
`make test-boot` a põe).
"""

import itertools
import os
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

from tests.python.utils.bitmanip import CORNERS, INSTRUCTIONS, Instruction

ROOT = Path(__file__).resolve().parents[2]
CROSS = os.environ.get("CROSS", "riscv32-unknown-elf-")
SPIKE = os.environ.get("SPIKE", "spike")
ISA = "rv32i_zba_zbb_zbs_zbc_zbkb_zbkc_zbkx"
IMMEDIATE = 13
# Segundos operandos por primeiro operando, tirados dos cantos.
SECOND_OPERANDS = 7


def _assembly(instr: Instruction, second: int) -> str:
    """Escreve a instrução com operandos em t0 e t1 e destino em t2.

    Parameters
    ----------
    instr : Instruction
        Instrução.
    second : int
        Imediato das formas com imediato.

    Returns
    -------
    str
        Linha de montagem.
    """
    if instr.rs2 is not None:
        return f"{instr.name} t2, t0"
    if instr.immediate:
        return f"{instr.name} t2, t0, {second}"
    return f"{instr.name} t2, t0, t1"


def _program(count: int) -> str:
    """Monta o programa que confere cada instrução nos operandos.

    Parameters
    ----------
    count : int
        Quantidade de cantos usados como segundo operando.

    Returns
    -------
    str
        Fonte em linguagem de montagem.
    """
    lines = [
        '    .section .text.init, "ax"',
        "    .globl _start",
        "_start:",
    ]
    case = 0
    for instr in INSTRUCTIONS:
        for i, rs1 in enumerate(CORNERS):
            step = max(1, len(CORNERS) // count)
            for rs2 in itertools.islice(CORNERS, i % 3, None, step):
                second = rs2 & 31 if instr.immediate else rs2
                case += 1
                lines += [
                    f"    li gp, {case}",
                    f"    li t0, {rs1:#x}",
                    f"    li t1, {rs2:#x}",
                    f"    {_assembly(instr, second)}",
                    f"    li t3, {instr.spec(rs1, second):#x}",
                    "    bne t2, t3, fail",
                ]
    lines += [
        "    li gp, 0",
        "fail:",
        "    slli gp, gp, 1",
        "    ori gp, gp, 1",
        "    la t0, tohost",
        "    sw gp, 0(t0)",
        "    sw zero, 4(t0)",
        "spin:",
        "    j spin",
        '    .section .tohost, "aw"',
        "    .align 6",
        "    .globl tohost",
        "tohost:",
        "    .dword 0",
        "    .globl fromhost",
        "fromhost:",
        "    .dword 0",
    ]
    return "\n".join(lines) + "\n"


def _run(*command: str) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(
        command, check=False, capture_output=True, timeout=600
    )


def _assemble(source: str, work: Path, name: str) -> Path:
    """Monta uma fonte.

    Parameters
    ----------
    source : str
        Fonte em linguagem de montagem.
    work : Path
        Pasta de trabalho.
    name : str
        Nome base dos arquivos.

    Returns
    -------
    Path
        Objeto montado.

    Raises
    ------
    SystemExit
        Se o montador falhar.
    """
    text = work / f"{name}.S"
    text.write_text(source, encoding="utf-8")
    obj = work / f"{name}.o"
    done = _run(
        f"{CROSS}as", f"-march={ISA}", "-mabi=ilp32", "-o", str(obj), str(text)
    )
    if done.returncode != 0:
        raise SystemExit(done.stderr.decode())
    return obj


def check_encodings(work: Path) -> int:
    """Compara a codificação do modelo com a do montador.

    Parameters
    ----------
    work : Path
        Pasta de trabalho.

    Returns
    -------
    int
        Quantidade de instruções com codificação diferente.
    """
    lines = [_assembly(i, IMMEDIATE) for i in INSTRUCTIONS]
    obj = _assemble("\n".join(lines) + "\n", work, "encodings")
    binary = work / "encodings.bin"
    _run(
        f"{CROSS}objcopy", "-O", "binary", "-j", ".text", str(obj), str(binary)
    )
    data = binary.read_bytes()
    failures = 0
    for index, instr in enumerate(INSTRUCTIONS):
        (got,) = struct.unpack_from("<I", data, 4 * index)
        field = IMMEDIATE if instr.immediate else 6
        want = instr.encode(7, 5, field)
        if got != want:
            print(f"FALHA: {instr.name} {got:#010x} != {want:#010x}")
            failures += 1
    return failures


def check_results(work: Path) -> int:
    """Roda no Spike o programa que confere os resultados.

    Parameters
    ----------
    work : Path
        Pasta de trabalho.

    Returns
    -------
    int
        Código de saída do Spike: 0 quando tudo confere, senão o número
        do primeiro caso que falhou.
    """
    obj = _assemble(_program(SECOND_OPERANDS), work, "results")
    elf = work / "results.elf"
    linked = _run(
        f"{CROSS}ld",
        "-m",
        "elf32lriscv",
        "-T",
        str(ROOT / "tests/boot/link.ld"),
        str(obj),
        "-o",
        str(elf),
    )
    if linked.returncode != 0:
        raise SystemExit(linked.stderr.decode())
    done = _run(
        SPIKE,
        f"--isa={ISA}",
        "--disable-dtb",
        "-m0x80000000:0x100000",
        str(elf),
    )
    if done.returncode != 0:
        print(done.stdout.decode(), done.stderr.decode())
    return done.returncode


def main() -> None:
    """Confere codificações e resultados e sai com 1 se algo diferir."""
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        encodings = check_encodings(work)
        status = check_results(work)
    print(
        f"bitmanip: {len(INSTRUCTIONS)} instruções,"
        f" {encodings} codificações diferentes, Spike saiu com {status}"
    )
    sys.exit(1 if encodings or status else 0)


if __name__ == "__main__":
    main()
