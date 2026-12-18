#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Monta cada fragmento de boot em todas as combinações das macros.

Para cada fragmento de ``src/<Extensão>/boot.inc`` o script gera um
``boot_config.h`` e um ``wrap.S``, monta com o toolchain RISC-V e
confere o disassembly: cada fragmento desligado não gera nada, ligado
gera a quantidade esperada de instruções, e em cada combinação válida
das macros das sete extensões a saída é a concatenação ordenada dos
fragmentos. Roda da raiz do repositório::

    uv run tests/boot/assemble.py

O prefixo das ferramentas vem de CROSS (``riscv32-unknown-elf-`` por
padrão) e o ``-march`` e o ``-mabi`` das variáveis MARCH e ABI. Sai com
1 se alguma verificação falhar e com o código da ferramenta se uma
delas falhar ao rodar.
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path

CORE_ROOT = Path(__file__).resolve().parents[2]
CROSS = os.environ.get("CROSS", "riscv32-unknown-elf-")
DEFAULT_MARCH = "rv32i_zicsr_zifencei"
DEFAULT_ABI = "ilp32"

# Todas as macros que boot_config.h define, na ordem em que o Tools as
# escreve.
BOOT_MACROS = (
    "RV_ISA_M",
    "RV_ISA_ZMMUL",
    "RV_ISA_ZICSR",
    "RV_ISA_ZICNTR",
    "RV_ISA_ZIHPM",
    "RV_ISA_ZIFENCEI",
    "RV_ISA_ZICCLSM",
    "RV_ISA_ZIMOP",
    "RV_ISA_ZICOND",
    "RV_ISA_ZIHINTNTL",
    "RV_ISA_ZIHINTPAUSE",
    "RV_PRIV_M_INTERRUPTS",
    "RV_ISA_SSCOFPMF",
    "RV_ISA_SMRNMI",
    "RV_PRIV_ACCESS_FAULTS",
    "RV_ISA_U",
    "RV_RVE",
    "RV32_TEST_WAIT",
    "RV_ISA_ZCMT",
)

# Fragmentos na ordem fixa de inclusão do contrato.
BOOT_FRAGMENTS = (
    "Zicsr",
    "Zicntr",
    "Zihpm",
    "Sscofpmf",
    "Zcmt",
    "Smrnmi",
    "Zifencei",
)

# Instruções de cada fragmento com a sua macro e as interrupções
# ligadas.
SOLO_COUNT = {
    "Zicsr": 7,
    "Zicntr": 6,
    "Zihpm": 89,
    "Sscofpmf": 31,
    "Smrnmi": 1,
    "Zcmt": 1,
    "Zifencei": 1,
}
SOLO_MACRO = {
    "Zicsr": "RV_ISA_ZICSR",
    "Zicntr": "RV_ISA_ZICNTR",
    "Zihpm": "RV_ISA_ZIHPM",
    "Sscofpmf": "RV_ISA_SSCOFPMF",
    "Smrnmi": "RV_ISA_SMRNMI",
    "Zcmt": "RV_ISA_ZCMT",
    "Zifencei": "RV_ISA_ZIFENCEI",
}

# Macros das extensões sem estado e do ambiente, que não mudam a saída.
EXTRA_MACROS = (
    "RV_ISA_M=1 RV_ISA_ZMMUL=1 RV_ISA_ZICCLSM=1 RV_ISA_ZIMOP=1 "
    "RV_ISA_ZICOND=1 RV_ISA_ZIHINTNTL=1 RV_ISA_ZIHINTPAUSE=1 "
    "RV_PRIV_ACCESS_FAULTS=1 RV32_TEST_WAIT=1"
)

# Registradores permitidos: x0 e t0 a t2.
ALLOWED_REGISTERS = frozenset({"x0", "x5", "x6", "x7"})
REGISTER = re.compile(r"\bx[0-9]+\b")
EXPECTED_SYMBOL = re.compile(r" [bdtn] \.(bss|data|text|riscv\.attributes)$")
TRAP_SYMBOL = re.compile(r"^ +U rv32_boot_trap$")
NO_IRQ_LENGTH = 24
BYTES_PER_INSTRUCTION = 4
COMBINATIONS = 256
MIN_FIELDS = 3
NEWLINE = "\n"


def leave_virtualenv() -> None:
    """Tira o ambiente do `uv run` do PATH das ferramentas externas.

    O toolchain usa o `python3` do sistema; o `python3` do ambiente
    temporário do uv não tem as dependências dele.
    """
    if sys.prefix == sys.base_prefix:
        return
    venv_bin = str(Path(sys.prefix) / "bin")
    entries = os.environ.get("PATH", "").split(os.pathsep)
    kept = [entry for entry in entries if entry != venv_bin]
    os.environ["PATH"] = os.pathsep.join(kept)
    os.environ.pop("VIRTUAL_ENV", None)


def run_tool(command: Sequence[str]) -> str:
    """Roda uma ferramenta do toolchain e devolve a saída padrão.

    Parameters
    ----------
    command : Sequence[str]
        Comando e argumentos.

    Returns
    -------
    str
        Saída padrão do comando.

    Raises
    ------
    subprocess.CalledProcessError
        Se o comando sair com código diferente de zero.
    """
    result = subprocess.run(
        command,
        stdout=subprocess.PIPE,
        text=True,
        check=True,
    )
    return result.stdout


def write_config(path: Path, pairs: Sequence[str]) -> None:
    """Escreve o boot_config.h com todas as macros em 0 e as dadas.

    Parameters
    ----------
    path : Path
        Arquivo a escrever.
    pairs : Sequence[str]
        Macros ``NOME=valor`` que trocam o 0; nomes fora de
        ``BOOT_MACROS`` são ignorados.
    """
    value: dict[str, str] = dict.fromkeys(BOOT_MACROS, "0")
    for pair in pairs:
        name, _, setting = pair.partition("=")
        value[name] = setting
    lines = ["#ifndef RV32_BOOT_CONFIG_H", "#define RV32_BOOT_CONFIG_H"]
    lines.extend(f"#define {macro} {value[macro]}" for macro in BOOT_MACROS)
    lines.append("#endif")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def write_wrapper(path: Path, fragments: Sequence[str]) -> None:
    """Escreve um .S que inclui o boot_config.h e os fragmentos.

    Parameters
    ----------
    path : Path
        Arquivo a escrever.
    fragments : Sequence[str]
        Fragmentos a incluir, na ordem.
    """
    lines = ['#include "boot_config.h"']
    lines.extend(f'#include "{name}/boot.inc"' for name in fragments)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def instructions(obj: Path) -> list[str]:
    """Lista as instruções de um .o, sem endereço nem codificação.

    Parameters
    ----------
    obj : Path
        Arquivo objeto.

    Returns
    -------
    list[str]
        O texto de cada instrução, na ordem do disassembly.
    """
    dump = run_tool([f"{CROSS}objdump", "-d", "-M", "numeric", str(obj)])
    result: list[str] = []
    for line in dump.splitlines():
        fields = line.split("\t")
        if len(fields) >= MIN_FIELDS:
            result.append(" ".join(fields[2:]))
    return result


def text_size(obj: Path) -> int:
    """Diz o tamanho em bytes da seção de texto de um .o.

    Parameters
    ----------
    obj : Path
        Arquivo objeto.

    Returns
    -------
    int
        Bytes de texto.
    """
    return int(size_fields(obj)[0])


def size_fields(obj: Path) -> list[str]:
    """Lê a linha de dados do ``size`` de um .o.

    Parameters
    ----------
    obj : Path
        Arquivo objeto.

    Returns
    -------
    list[str]
        Os campos text, data, bss, dec, hex e o nome.
    """
    lines = run_tool([f"{CROSS}size", str(obj)]).splitlines()
    return lines[1].split()


def assemble_file(
    source: Path, obj: Path, march: str, abi: str, include: Path
) -> None:
    """Monta um .S em um .o procurando o boot_config.h em ``include``.

    Parameters
    ----------
    source : Path
        Fonte em assembly.
    obj : Path
        Arquivo objeto de saída.
    march : str
        Valor do ``-march``.
    abi : str
        Valor do ``-mabi``.
    include : Path
        Pasta do boot_config.h.
    """
    command = [
        f"{CROSS}gcc",
        "-c",
        "-x",
        "assembler-with-cpp",
        "-nostdlib",
        f"-march={march}",
        f"-mabi={abi}",
        f"-I{include}",
        f"-I{CORE_ROOT / 'src'}",
        str(source),
        "-o",
        str(obj),
    ]
    run_tool(command)


@dataclass
class Suite:
    """Contadores e pasta de trabalho de uma execução."""

    work: Path
    checks: int = 0
    failures: int = 0

    def expect(self, passed: bool, description: str) -> None:
        """Registra uma verificação e imprime a falha, se houver.

        Parameters
        ----------
        passed : bool
            Se a condição se cumpriu.
        description : str
            Descrição que acompanha a falha.
        """
        self.checks += 1
        if not passed:
            print(f"FALHA: {description}", flush=True)
            self.failures += 1

    def build(self, name: str, macros: str, fragments: Sequence[str]) -> Path:
        """Monta os fragmentos com as macros dadas.

        Parameters
        ----------
        name : str
            Nome da pasta de trabalho da montagem.
        macros : str
            Lista ``NOME=valor`` separada por espaço.
        fragments : Sequence[str]
            Fragmentos a incluir, na ordem.

        Returns
        -------
        Path
            O objeto montado, ``wrap.o``.
        """
        return self.build_for(name, macros, fragments, None, None)

    def build_for(
        self,
        name: str,
        macros: str,
        fragments: Sequence[str],
        march: str | None,
        abi: str | None,
    ) -> Path:
        """Monta como ``build``, com ``-march`` e ``-mabi`` opcionais.

        Parameters
        ----------
        name : str
            Nome da pasta de trabalho da montagem.
        macros : str
            Lista ``NOME=valor`` separada por espaço.
        fragments : Sequence[str]
            Fragmentos a incluir, na ordem.
        march : str or None
            ``-march``; se None vale MARCH do ambiente ou o padrão.
        abi : str or None
            ``-mabi``; se None vale ABI do ambiente ou o padrão.

        Returns
        -------
        Path
            O objeto montado, ``wrap.o``.
        """
        folder = self.work / name
        folder.mkdir(parents=True, exist_ok=True)
        write_config(folder / "boot_config.h", macros.split())
        write_wrapper(folder / "wrap.S", fragments)
        assemble_file(
            folder / "wrap.S",
            folder / "wrap.o",
            march or os.environ.get("MARCH", DEFAULT_MARCH),
            abi or os.environ.get("ABI", DEFAULT_ABI),
            folder,
        )
        return folder / "wrap.o"

    def check_object(self, obj: Path, label: str) -> None:
        """Confere o uso de registradores, símbolos, dado e pilha.

        O objeto só pode usar x0, x5, x6 e x7, não ter dado nem bss e só
        deixar indefinido o ``rv32_boot_trap``.

        Parameters
        ----------
        obj : Path
            Arquivo objeto.
        label : str
            Rótulo da verificação nas mensagens de falha.
        """
        bad = [
            register
            for line in instructions(obj)
            for register in REGISTER.findall(line)
            if register not in ALLOWED_REGISTERS
        ]
        self.expect(
            not bad,
            f"{label} usa registrador fora de t0 a t2: {NEWLINE.join(bad)}",
        )
        names = run_tool([f"{CROSS}nm", "-a", str(obj)]).splitlines()
        symbols = [
            line
            for line in names
            if not EXPECTED_SYMBOL.search(line)
            and not TRAP_SYMBOL.search(line)
        ]
        self.expect(
            not symbols,
            f"{label} define ou referencia símbolo: {NEWLINE.join(symbols)}",
        )
        fields = size_fields(obj)
        no_data = len(fields) < MIN_FIELDS or fields[1:3] == ["0", "0"]
        self.expect(no_data, f"{label} tem dado ou bss")


def solo_fragment(suite: Suite, fragment: str) -> None:
    """Confere um fragmento sozinho, desligado e ligado.

    Desligado não gera nada; ligado gera a quantidade esperada.

    Parameters
    ----------
    suite : Suite
        Contadores e pasta de trabalho.
    fragment : str
        Nome do fragmento.
    """
    macro = SOLO_MACRO[fragment]
    others = " ".join(f"{other}=1" for other in BOOT_MACROS if other != macro)
    off = suite.build(f"off_{fragment}", others, [fragment])
    suite.expect(
        text_size(off) == 0,
        f"{fragment} sem {macro} e com as outras macros ligadas "
        "gera instrução",
    )
    on = suite.build(
        f"on_{fragment}", f"{macro}=1 RV_PRIV_M_INTERRUPTS=1", [fragment]
    )
    count = SOLO_COUNT[fragment]
    suite.expect(
        text_size(on) == BYTES_PER_INSTRUCTION * count,
        f"{fragment} com {macro} não gera {count} instruções",
    )
    suite.check_object(on, fragment)


def zicsr_cases(suite: Suite) -> None:
    """Confere o Zicsr com e sem interrupções e com falhas de acesso.

    O Zicsr sem interrupções não escreve o mip.

    Parameters
    ----------
    suite : Suite
        Contadores e pasta de trabalho.
    """
    no_irq = suite.build("zicsr_no_irq", "RV_ISA_ZICSR=1", ["Zicsr"])
    suite.expect(
        text_size(no_irq) == NO_IRQ_LENGTH,
        "Zicsr sem interrupções não tem 6 instruções",
    )
    suite.expect(
        not any(re.search("csrw.*mip", i) for i in instructions(no_irq)),
        "Zicsr sem interrupções escreve mip",
    )
    irq = suite.build(
        "zicsr_irq", "RV_ISA_ZICSR=1 RV_PRIV_M_INTERRUPTS=1", ["Zicsr"]
    )
    suite.expect(
        any(re.search("csrw mip,x0", i) for i in instructions(irq)),
        "Zicsr com interrupções não zera mip",
    )
    access = suite.build(
        "zicsr_af", "RV_ISA_ZICSR=1 RV_PRIV_ACCESS_FAULTS=1", ["Zicsr"]
    )
    suite.expect(
        text_size(access) == NO_IRQ_LENGTH,
        "ACCESS_FAULTS muda o fragmento do Zicsr",
    )


def is_valid(bits: int) -> bool:
    """Diz se a combinação de macros é válida.

    O Zicntr, o Zihpm, o Smrnmi e o Zcmt exigem o Zicsr, e o Sscofpmf
    exige o Zihpm e as interrupções.

    Parameters
    ----------
    bits : int
        Bits 0 a 7: Zicsr, Zicntr, Zihpm, Sscofpmf, interrupções,
        Zifencei, Smrnmi e Zcmt.

    Returns
    -------
    bool
        True se a combinação vale.
    """
    zicsr, zicntr, zihpm = bits & 1, (bits >> 1) & 1, (bits >> 2) & 1
    sscof, irq = (bits >> 3) & 1, (bits >> 4) & 1
    smrnmi = (bits >> 6) & 1
    zcmt = (bits >> 7) & 1
    if (zicntr or zihpm or smrnmi or zcmt) and not zicsr:
        return False
    return not (sscof and (not zihpm or not irq))


def combo_macros(bits: int) -> str:
    """Escreve as macros de uma combinação, na ordem do contrato.

    Parameters
    ----------
    bits : int
        Bits da combinação, como em ``is_valid``.

    Returns
    -------
    str
        Lista ``NOME=valor`` separada por espaço.
    """
    names = (
        "RV_ISA_ZICSR",
        "RV_ISA_ZICNTR",
        "RV_ISA_ZIHPM",
        "RV_ISA_SSCOFPMF",
        "RV_PRIV_M_INTERRUPTS",
        "RV_ISA_ZIFENCEI",
        "RV_ISA_SMRNMI",
        "RV_ISA_ZCMT",
    )
    values = [f"{name}={(bits >> n) & 1}" for n, name in enumerate(names)]
    return " ".join(values)


def combination(suite: Suite, bits: int) -> None:
    """Confere uma combinação válida das macros das sete extensões.

    Parameters
    ----------
    suite : Suite
        Contadores e pasta de trabalho.
    bits : int
        Bits da combinação, como em ``is_valid``.
    """
    macros = combo_macros(bits)
    name = f"combo_{bits}"
    fragments = list(BOOT_FRAGMENTS)
    obj = suite.build(name, macros, fragments)
    # O resultado é a concatenação, na ordem, dos fragmentos sozinhos.
    expected: list[str] = []
    for fragment in fragments:
        solo = suite.build(f"{name}_{fragment}", macros, [fragment])
        expected.extend(instructions(solo))
    actual = instructions(obj)
    for file, lines in (("expected", expected), ("actual", actual)):
        text = "".join(f"{line}\n" for line in lines)
        (suite.work / name / f"{file}.txt").write_text(text, encoding="utf-8")
    suite.expect(
        expected == actual,
        f"combinação {macros} não é a concatenação ordenada dos fragmentos",
    )
    check_fence(suite, bits, macros, actual)
    suite.check_object(obj, macros)
    # As macros sem estado e as do ambiente não mudam nada.
    extras = suite.build(
        f"{name}_extras", f"{macros} {EXTRA_MACROS}", fragments
    )
    suite.expect(
        obj.read_bytes() == extras.read_bytes(),
        f"macros sem estado mudam a saída em {macros}",
    )
    # RV32E: a mesma saída com o -march e o -mabi do RV32E.
    rv32e = suite.build_for(
        f"{name}_e",
        f"{macros} RV_RVE=1",
        fragments,
        "rv32e_zicsr_zifencei",
        "ilp32e",
    )
    suite.expect(
        instructions(rv32e) == actual,
        f"RV32E gera instruções diferentes em {macros}",
    )


def check_fence(
    suite: Suite, bits: int, macros: str, actual: list[str]
) -> None:
    """Confere a presença do ``fence.i`` conforme o Zifencei.

    Parameters
    ----------
    suite : Suite
        Contadores e pasta de trabalho.
    bits : int
        Bits da combinação, como em ``is_valid``.
    macros : str
        Macros da combinação, para a mensagem de falha.
    actual : list[str]
        Instruções montadas da combinação.
    """
    if (bits >> 5) & 1:
        last = actual[-1] if actual else ""
        suite.expect(
            last == "fence.i", f"fence.i não é a última instrução em {macros}"
        )
    else:
        suite.expect(
            not any(re.search("fence.i", i) for i in actual),
            f"fence.i sem Zifencei em {macros}",
        )


def run_all(suite: Suite) -> int:
    """Roda todas as verificações e devolve a quantidade de combinações.

    Parameters
    ----------
    suite : Suite
        Contadores e pasta de trabalho.

    Returns
    -------
    int
        Combinações válidas conferidas.
    """
    for fragment in BOOT_FRAGMENTS:
        solo_fragment(suite, fragment)
    zicsr_cases(suite)
    combos = 0
    for bits in range(COMBINATIONS):
        if is_valid(bits):
            combos += 1
            combination(suite, bits)
    return combos


def main() -> None:
    """Roda a suíte e sai com 1 se alguma verificação falhou."""
    leave_virtualenv()
    work = Path(tempfile.mkdtemp())
    suite = Suite(work)
    try:
        combos = run_all(suite)
    except subprocess.CalledProcessError as error:
        tool = Path(str(error.cmd[0])).name
        print(
            f"assemble: {tool} saiu com código {error.returncode}",
            file=sys.stderr,
        )
        sys.exit(error.returncode)
    except FileNotFoundError as error:
        print(f"assemble: {error}", file=sys.stderr)
        sys.exit(127)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print(
        f"assemble: {suite.checks} verificações em {combos} combinações, "
        f"{suite.failures} falhas"
    )
    sys.exit(1 if suite.failures else 0)


if __name__ == "__main__":
    main()
