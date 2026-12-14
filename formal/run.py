#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Verificação formal do Core com o SymbiYosys.

Cobre o banco de CSRs, a unidade de traps, os contadores, o registro de
fusão, o decodificador Zimop, o Zicond e o registro de retirada. Precisa
de ghdl, yosys, sby, sed e do engine escolhido por FORMAL_ENGINE, todos
presentes na imagem ci-vhdl. Roda de qualquer pasta::

    FORMAL_ENGINE=bitwuzla uv run --script formal/run.py

FORMAL_ENGINE vale yices, bitwuzla (o padrão) ou abc-bmc3. Os dois
primeiros são solvers SMT do engine smtbmc; o abc-bmc3 é o verificador
de modelos limitado do ABC, que não tem indução nem cover e por isso
pula essas provas. FORMAL_TIMEOUT (segundos, 900 por padrão) limita cada
prova.

CONFIG_FILE, quando definido, é um config_pkg que ocupa o lugar de
src/common/src/config_pkg.vhd na lista de fontes das provas que o
seguem (as variantes de formal/configs.yaml, escritas por
formal/config_variant.sh). As unidades que as provas dividem com os
outros repositórios (o counter64, por exemplo) são provadas no
repositório delas.

Além do relatório, a execução grava build/formal/result-<engine>.tsv,
com uma linha por prova e as colunas id, esperado (pass ou fail),
veredito (pass, fail, error ou skip), código de saída do sby,
milissegundos e rótulo, que o formal/aggregate.py junta entre os
engines. Os mutantes do VHDL estão em formal/mutants.json.

Um aviso é um erro. Toda saída do ghdl e do sby ou yosys (provas e
mutantes) passa por ``Formal.scan_warnings``; qualquer linha com a
palavra "warning" faz a execução falhar, com o arquivo e a linha. As
opções que escondem avisos (-Wno-*) não são usadas: a causa do aviso se
corrige no VHDL ou nas provas.

Os testes da guarda chamam ``run.py --scan <log> [skipped]``, que só
varre o log e sai com 1 se achar um aviso.
"""

import filecmp
import json
import os
import re
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import cast

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/formal"
SRC = ROOT / "src"
FORMAL = ROOT / "formal"
# Envoltórios VHDL das provas, na pasta de VHDL de teste.
WRAPPERS = ROOT / "tests/vhdl"
SBY_FAIL = 2
SBY_ERROR = 16
SBY_TIMEOUT = 124
ENGINES = ("yices", "bitwuzla", "abc-bmc3")
LABEL_WIDTH = 62
ABC = "abc-bmc3"

# O ABC imprime "Warning:" sobre o arquivo AIGER que o SymbiYosys
# entrega a ele, para anunciar quantas saídas lê como restrições (as
# suposições e o clock do passo clk2ff) ou que não há nenhuma. Elas
# descrevem o formato de arquivo da ferramenta, não o projeto nem as
# provas. Os avisos sobre o clock como bit sem driver não valem: o
# prove achata o projeto e remove os apelidos do clock antes de
# projeto e remove os apelidos do clock antes de escrever o AIGER.
ABC_NOTES = re.compile(
    r"(engine_0: Warning: (The last (output is|[0-9]+ outputs are)"
    r" interpreted as (a )?constraints?\.|The network has no"
    r" constraints\.))$"
)
# A outra mensagem do ABC, logo antes de recusar um projeto sem
# registradores. Só vale para a prova que vira skip por esse motivo,
# porque a recusa é a resposta e não há veredito a proteger.
ABC_COMBINATIONAL = re.compile(
    r"engine_0: Warning: The network is combinational\.$"
)
WARNING_WORD = re.compile(
    r"(^|[^A-Za-z0-9_])warnings?([^A-Za-z0-9_]|$)", re.IGNORECASE
)
WARNING_SUMMARY = re.compile(
    r"warnings?: 0 (unique )?(messages|total)", re.IGNORECASE
)

DEFAULT_CONFIG = SRC / "common/src/config_pkg.vhd"
BANK = SRC / "Zihpm/hpm_counter_bank.vhd"
# Fontes de uma netlist, em ordem de análise; o config_pkg e o banco de
# contadores de eventos podem ser trocados por unidade.
NETLIST_SOURCES = (
    SRC / "common/src/utils_pkg.vhd",
    DEFAULT_CONFIG,
    SRC / "shared/pipeline_types.vhd",
    SRC / "shared/decode_pkg.vhd",
    SRC / "shared/byte_mask_consts.vhd",
    SRC / "shared/opcode_consts.vhd",
    SRC / "shared/funct3_consts.vhd",
    SRC / "shared/funct7_consts.vhd",
    SRC / "shared/alu_consts.vhd",
    SRC / "shared/ext_imm_consts.vhd",
    SRC / "shared/ext_ram_consts.vhd",
    SRC / "shared/wb_sel_consts.vhd",
    SRC / "Zimop/zimop_consts.vhd",
    SRC / "Zihintntl/zihintntl_consts.vhd",
    SRC / "Zihintpause/zihintpause_consts.vhd",
    SRC / "common/src/flip_flop.vhd",
    SRC / "common/src/generic_register.vhd",
    SRC / "shared/mem_map_consts.vhd",
    SRC / "shared/word_consts.vhd",
    SRC / "Zicond/zicond_consts.vhd",
    SRC / "Zicsr/trap_consts.vhd",
    SRC / "Zicsr/csr_addr_consts.vhd",
    SRC / "Zicsr/csr_event_consts.vhd",
    SRC / "Zicsr/csr_value_consts.vhd",
    SRC / "Zicsr/irq_consts.vhd",
    SRC / "common/src/mux_tree.vhd",
    SRC / "common/src/counter64.vhd",
    SRC / "Zicntr/tick_divider.vhd",
    BANK,
    SRC / "Zihpm/csr_hpm_bank.vhd",
    SRC / "Zicntr/csr_counter_bank.vhd",
    SRC / "Zicsr/csr_inhibit_bank.vhd",
    SRC / "Zicsr/csr_mmode_bank.vhd",
)
CORE_PROFILE = ROOT / "profiles/rv32im_zicsr.yaml"
CORE_FILE = SRC / "core/core.vhd"
# O decodificador mestre e os decodificadores que ele instancia, na ordem de análise.
HUB_SOURCES = (
    SRC / "shared/control_unit.vhd",
    SRC / "M/m_decode.vhd",
    SRC / "Zicond/zicond_decode.vhd",
    SRC / "Zimop/zimop_decode.vhd",
    SRC / "Zicsr/csr_decode.vhd",
    SRC / "Zifencei/fencei_decode.vhd",
    SRC / "Zihintntl/zihintntl_decode.vhd",
    SRC / "Zihintpause/zihintpause_decode.vhd",
)
# Constantes das extensões que têm decodificador, todas ligadas na prova do decode_hub.
HUB_EXTENSIONS = (
    "-gisa_m=true",
    "-gisa_zmmul=true",
    "-gisa_zicsr=true",
    "-gisa_zicond=true",
    "-gisa_zimop=true",
    "-gisa_zifencei=true",
    "-gisa_zihintntl=true",
    "-gisa_zihintpause=true",
)
STAGE_EX = SRC / "core/stage_ex.vhd"
IRQ_PROBES = (
    "pr_en=dut.inst_mmode_bank.irq_en_reg",
    "pr_mie=dut.inst_mmode_bank.mstatus_mie",
    "pr_mpie=dut.inst_mmode_bank.mstatus_mpie",
    "pr_mode=dut.inst_mmode_bank.mtvec_mode",
    "pr_mtvec=dut.inst_mmode_bank.mtvec_reg",
)
# Sonda do vetor que diz qual banco de CSRs reconhece o endereço.
BANK_PROBES = ("pr_claims=dut.bank_claims",)


class FormalError(Exception):
    """Falha que interrompe a execução inteira."""


@dataclass(frozen=True)
class Unit:
    """Uma netlist: o arquivo analisado por último e como sintetizá-lo.

    ``replaces`` nomeia o arquivo da lista de fontes que ``vhdl`` (um
    mutante) substitui; ``bank`` troca o banco de contadores de eventos;
    ``config`` troca o config_pkg; ``extra`` acrescenta fontes antes de
    ``vhdl``; ``top`` é o topo analisado depois quando o mutante
    substitui uma fonte que o topo instancia.
    """

    vhdl: Path
    entity: str
    name: str
    generics: tuple[str, ...] = ()
    config: Path | None = None
    extra: tuple[Path, ...] = ()
    replaces: Path | None = None
    bank: Path | None = None
    top: Path | None = None


@dataclass(frozen=True)
class Proof:
    """Uma chamada ao sby: netlist, propriedades, modo e opções.

    ``probes`` liga fios de ``props`` a redes da netlist achatada
    (``<fio>=<rede>``), para uma invariante que amarra um modelo ao
    registrador da unidade.
    """

    netlist: str
    props: Path
    mode: str
    depth: int
    defines: str
    tag: str
    probes: tuple[str, ...] = ()


@dataclass(frozen=True)
class Outcome:
    """Resultado de uma prova, como o ``expect`` o registra.

    ``status`` é PASS, FAIL, SKIP ou ERROR; ``verdict`` é o texto da
    coluna do TSV.
    """

    status: str
    verdict: str
    rc: str = "0"
    ms: int = 0
    note: str = ""


@dataclass(frozen=True)
class Mutant:
    """Um defeito do VHDL que alguma prova precisa pegar.

    ``kind`` escolhe como a netlist é montada: ``unit`` (uma unidade),
    ``bank`` (o csr_file com o banco de contadores), ``tree`` (a árvore
    de fontes inteira, para o stage_ex) e ``core`` (o core inteiro).
    """

    kind: str
    name: str
    source: Path
    props: Path
    entity: str
    defines: str
    sed: str
    generics: tuple[str, ...]
    depth: int
    mode: str
    probes: bool
    extra: tuple[Path, ...]

    @staticmethod
    def load(raw: dict[str, object]) -> Mutant:
        """Monta um mutante de uma entrada de formal/mutants.json."""
        depth = raw["depth"]
        if not isinstance(depth, int):
            raise FormalError(f"mutants.json: bad entry {raw['name']}")
        return Mutant(
            kind=str(raw["kind"]),
            name=str(raw["name"]),
            source=ROOT / str(raw["source"]),
            props=ROOT / str(raw["props"]),
            entity=str(raw["entity"]),
            defines=str(raw["defines"]),
            sed=str(raw["sed"]),
            generics=strings(raw["generics"]),
            depth=depth,
            mode=str(raw["mode"]),
            probes=bool(raw["probes"]),
            extra=tuple(ROOT / item for item in strings(raw["extra"])),
        )


def strings(value: object) -> tuple[str, ...]:
    """Devolve os textos de uma lista JSON como tupla."""
    if not isinstance(value, list):
        raise FormalError("mutants.json: a list was expected")
    items = cast(list[object], value)
    return tuple(str(item) for item in items)


def load_mutants() -> tuple[Mutant, ...]:
    """Lê os mutantes de formal/mutants.json, na ordem do arquivo."""
    text = (FORMAL / "mutants.json").read_text(encoding="utf-8")
    raws = json.loads(text)
    return tuple(Mutant.load(raw) for raw in raws)


def leave_virtualenv() -> None:
    """Tira o ambiente do `uv run` do PATH das ferramentas externas.

    O sby e o yosys usam o `python3` do sistema, com as dependências
    deles; o `python3` do ambiente temporário do uv não as tem.
    """
    if sys.prefix == sys.base_prefix:
        return
    venv_bin = str(Path(sys.prefix) / "bin")
    entries = os.environ.get("PATH", "").split(os.pathsep)
    kept = [entry for entry in entries if entry != venv_bin]
    os.environ["PATH"] = os.pathsep.join(kept)
    os.environ.pop("VIRTUAL_ENV", None)


def tool(name: str) -> str:
    """Resolve o caminho de uma ferramenta externa no PATH."""
    path = shutil.which(name)
    if path is None:
        raise FormalError(f"{name} not found in PATH")
    return path


def run_tool(command: list[str], log: Path, stdout: Path | None = None) -> int:
    """Roda um comando em build/formal e acrescenta o stderr ao log."""
    with log.open("a", encoding="utf-8") as err:
        if stdout is None:
            return subprocess.run(
                command, cwd=OUT, stderr=err, check=False
            ).returncode
        with stdout.open("w", encoding="utf-8") as out:
            return subprocess.run(
                command, cwd=OUT, stdout=out, stderr=err, check=False
            ).returncode


def shown_path(log: Path) -> str:
    """Caminho do log como a mensagem de aviso o mostra."""
    try:
        return str(log.relative_to(ROOT))
    except ValueError:
        return str(log)


def is_excused(numbered: str, notes: bool, combinational: bool) -> bool:
    """Diz se a linha ``<número>:<texto>`` com "warning" é aceita.

    São aceitos o resumo "Warnings: 0" do yosys, as notas do ABC
    (``notes``) e a recusa de um projeto combinacional
    (``combinational``).
    """
    return bool(
        WARNING_SUMMARY.search(numbered)
        or (notes and ABC_NOTES.search(numbered))
        or (combinational and ABC_COMBINATIONAL.search(numbered))
    )


def split_generics(generics: tuple[str, ...]) -> tuple[str, tuple[str, ...]]:
    """Separa as constantes do config_pkg dos genéricos que sobram.

    As constantes (-gisa_*, -gpriv_*, -gmem_* e -grve, na forma de
    genérico) viram a lista ``CONSTANTE=valor`` do config_variant.sh;
    o resto vai ao GHDL.
    """
    sets = ""
    flags: list[str] = []
    for flag in generics:
        key, _, value = flag.removeprefix("-g").partition("=")
        if key.lower().startswith(("rve", "isa_", "priv_", "mem_")):
            sets += f" {key.upper()}={value}"
        else:
            flags.append(flag)
    return sets, tuple(flags)


def unit_files(unit: Unit, config: Path) -> list[Path]:
    """Lista de fontes da unidade, na ordem de análise do GHDL."""
    trade = {DEFAULT_CONFIG: config, BANK: unit.bank or BANK}
    files = [trade.get(source, source) for source in NETLIST_SOURCES]
    if unit.replaces in files:
        files[files.index(unit.replaces)] = unit.vhdl
        return [*files, *unit.extra, *([unit.top] if unit.top else [])]
    if unit.replaces in unit.extra:
        extra = [unit.vhdl if f == unit.replaces else f for f in unit.extra]
        return [*files, *extra]
    return [*files, *unit.extra, unit.vhdl]


def sby_file(engine: str, proof: Proof) -> str:
    """Texto do arquivo .sby da prova."""
    probe_lines = ""
    if proof.probes:
        probe_lines = "hierarchy -top props\nproc\nflatten\ncd props"
        for probe in proof.probes:
            wire, _, net = probe.partition("=")
            probe_lines += f"\nconnect -set {wire} {net}"
        probe_lines += "\ncd"
    if engine == ABC:
        engine_line = "abc bmc3"
        options = "aigsmt none"
        script = (
            "flatten\nsetundef -undriven -anyseq\nopt_clean -purge\n"
            "techmap\nopt -fast\nsetundef -anyseq"
        )
    else:
        engine_line = f"smtbmc {engine}"
        options = script = ""
    return (
        f"[options]\nmode {proof.mode}\ndepth {proof.depth}\n"
        f"{options}\n[engines]\n{engine_line}\n[script]\n"
        f"read_verilog -formal -sv {proof.defines} "
        f"{proof.netlist} {proof.props}\n{probe_lines}\n"
        f"prep -top props\n{script}\n"
        f"[files]\n{proof.netlist}\n{proof.props}\n"
    )


@dataclass
class Formal:
    """Estado de uma execução: engine, resultados, avisos e falha."""

    engine: str
    timeout_s: str
    config_file: Path | None = None
    warnings_file: Path | None = None
    fail: bool = False
    warnings: list[str] = field(default_factory=list[str])

    @property
    def results(self) -> Path:
        """Arquivo de resultados deste engine."""
        return OUT / f"result-{self.engine}.tsv"

    def scan_warnings(self, log: Path, skipped: bool = False) -> None:
        """Registra e imprime as linhas de ``log`` com "warning".

        A palavra vale inteira ou no plural, sem diferenciar
        maiúsculas (ghdl ":warning:", yosys "Warning:", sby
        "warning"). Um nome como warning_count não casa, porque o
        sublinhado faz parte da palavra, e o resumo "Warnings: 0 unique
        messages, 0 total" do yosys é ignorado. A exceção das notas do
        ABC vale só no abc-bmc3 e só nos logs do sby (um ``.log`` que
        não é ``.ghdl.log``); a da recusa de um projeto combinacional,
        só quando ``skipped`` é verdadeiro.
        """
        abc = self.engine == ABC
        notes = abc and log.suffix == ".log"
        notes = notes and not log.name.endswith(".ghdl.log")
        text = (OUT / log).read_text(encoding="utf-8", errors="replace")
        for number, line in enumerate(text.splitlines(), start=1):
            if not WARNING_WORD.search(line):
                continue
            numbered = f"{number}:{line}"
            if not is_excused(numbered, notes, abc and skipped):
                self._report(f"{shown_path(log)}:{numbered}")

    def _report(self, finding: str) -> None:
        """Guarda o achado, imprime no stderr e grava no arquivo."""
        message = f"formal: WARNING treated as error: {finding}"
        self.warnings.append(message)
        print(message, file=sys.stderr)
        if self.warnings_file is not None:
            with self.warnings_file.open("a", encoding="utf-8") as out:
                out.write(message + "\n")

    def expect(
        self, label: str, wanted: str, tag: str, outcome: Outcome
    ) -> None:
        """Compara o resultado com o esperado e o grava no TSV.

        Um ERROR (a ferramenta não chegou a um veredito) nunca casa,
        nem com um FAIL esperado; um SKIP é uma prova que este engine
        não faz e não é falha.
        """
        row = (
            tag,
            wanted.lower(),
            outcome.verdict,
            outcome.rc,
            str(outcome.ms),
            label,
        )
        with self.results.open("a", encoding="utf-8") as handle:
            handle.write("\t".join(row) + "\n")
        shown = f"{label:<{LABEL_WIDTH}}"
        if outcome.status == "SKIP":
            print(f"  skip  {shown} {outcome.note}")
        elif outcome.status == "ERROR":
            print(f"  ERROR {shown} {outcome.note}")
            self.fail = True
        elif outcome.status == wanted:
            print(f"  ok    {shown} {wanted} ({outcome.ms} ms)")
        else:
            print(f"  WRONG {shown} wanted {wanted}, got {outcome.status}")
            self.fail = True

    def config_variant(self, name: str) -> Path:
        """Escreve o config_pkg da variante ``name`` de configs.yaml.

        É o pacote padrão do Common-Components com as constantes da
        variante, na pasta de saída; o caminho é o ``Unit.config`` que o
        põe no lugar do padrão na lista de fontes.
        """
        target = OUT / f"config_{name}.vhd"
        self._config_script([name, str(target)])
        return target

    @staticmethod
    def _config_script(args: list[str], base: Path | None = None) -> None:
        """Roda formal/config_variant.sh, com o stdout no stderr."""
        env = dict(os.environ)
        if base is not None:
            env["CONFIG_BASE"] = str(base)
        command = ["bash", str(FORMAL / "config_variant.sh"), *args]
        result = subprocess.run(
            command, stdout=sys.stderr, env=env, check=False
        )
        if result.returncode != 0:
            raise FormalError(f"{' '.join(command)} failed")

    def _resolve(
        self, name: str, generics: tuple[str, ...], base: Path | None
    ) -> tuple[Path, tuple[str, ...]]:
        """O config_pkg da unidade e as flags que sobram para o GHDL."""
        sets, flags = split_generics(generics)
        config = base or self.config_file or DEFAULT_CONFIG
        if sets:
            target = OUT / f"cfg_{name}.vhd"
            self._config_script(["--set", sets, str(target)], config)
            config = target
        return config, flags

    @staticmethod
    def _must(rc: int, log: Path) -> None:
        """Interrompe a execução, com o log, se ``rc`` não for zero."""
        if rc != 0:
            print((OUT / log).read_text(encoding="utf-8"), file=sys.stderr)
            raise FormalError(f"command failed, see {log}")

    def _build(
        self,
        name: str,
        files: list[Path],
        entity: str,
        flags: tuple[str, ...],
    ) -> None:
        """Analisa ``files`` e sintetiza ``entity`` em ``<name>.v``."""
        work = OUT / f"work_{name}"
        log = OUT / f"{name}.ghdl.log"
        work.mkdir(parents=True, exist_ok=True)
        log.write_text("", encoding="utf-8")
        ghdl = tool("ghdl")
        for file in files:
            command = [ghdl, "-a", "--std=08", f"--workdir={work}", str(file)]
            self._must(run_tool(command, log), log)
        synth = [ghdl, "--synth", "--std=08", f"--workdir={work}"]
        synth += ["--out=verilog", *flags, entity]
        self._must(run_tool(synth, log, OUT / f"{name}.v"), log)
        self.scan_warnings(log)

    def netlist(self, unit: Unit) -> None:
        """Sintetiza no GHDL a netlist Verilog da entidade da unidade.

        O banco de CSRs é provado com a extensão M, como o valor de
        misa (0x40001100), sobre o pacote padrão. O mutante ocupa o
        lugar da unidade original na ordem de análise: ``replaces``
        nomeia o arquivo que ele substitui e ``vhdl`` é analisado no
        lugar dele; sem substituição, ``vhdl`` vem por último.
        """
        base = unit.config or self.config_file
        if base is None and unit.entity == "csr_file":
            base = self.config_variant("m")
        config, flags = self._resolve(unit.name, unit.generics, base)
        self._build(unit.name, unit_files(unit, config), unit.entity, flags)

    def netlist_tree(
        self,
        name: str,
        generics: tuple[str, ...],
        mutant: tuple[Path, Path] | None = None,
    ) -> None:
        """Netlist do stage_ex, que precisa da árvore de fontes inteira.

        Cada fonte do repositório é analisada na ordem do
        ``riscv-tools vhdl-sort``. ``mutant`` é o par (arquivo, cópia):
        a cópia ocupa o lugar do arquivo original.
        """
        config, flags = self._resolve(name, generics, None)
        ordered = self._sorted_sources()
        files: list[Path] = []
        for relative in ordered:
            source = ROOT / relative
            if mutant is not None and source == mutant[0]:
                source = mutant[1]
            files.append(config if source == DEFAULT_CONFIG else source)
        self._build(name, files, "stage_ex", flags)

    @staticmethod
    def _sorted_sources() -> list[str]:
        """As fontes VHDL do repositório na ordem do vhdl-sort."""
        own = sorted(
            str(path.relative_to(ROOT))
            for path in SRC.rglob("*.vhd")
            if (SRC / "common") not in path.parents
        )
        common = sorted(
            str(path.relative_to(ROOT))
            for path in (SRC / "common/src").glob("*.vhd")
        )
        result = subprocess.run(
            [tool("riscv-tools"), "vhdl-sort", *own, *common],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=True,
        )
        return result.stdout.split()

    def core_netlist(
        self, name: str, generics: tuple[str, ...], mutant: Path | None
    ) -> None:
        """Netlist do core inteiro, com as fontes do perfil zicsr.

        ``mutant`` ocupa o lugar do core.vhd.
        """
        config, flags = self._resolve(name, generics, None)
        text = CORE_PROFILE.read_text(encoding="utf-8")
        files: list[Path] = []
        for line in text.splitlines():
            item = line.removeprefix("  - ")
            if item == line or not item.endswith(".vhd"):
                continue
            source = ROOT / item
            if source == CORE_FILE and mutant is not None:
                source = mutant
            files.append(config if source == DEFAULT_CONFIG else source)
        self._build(name, files, "core", flags)

    def prove(self, proof: Proof) -> Outcome:
        """Roda o sby e devolve PASS, FAIL, SKIP ou ERROR.

        PASS é o código 0 do sby, FAIL é o 2 (um contraexemplo ou um
        objetivo que não se cobre) e qualquer outro (4 desconhecido, 8
        tempo esgotado, 16 erro, 124 o FORMAL_TIMEOUT) é ERROR: a
        ferramenta não chegou a um veredito. O abc-bmc3 só verifica
        propriedades limitadas de projetos com registradores, então
        responde SKIP para indução, cover e projeto combinacional.
        """
        if self.engine == ABC and proof.mode != "bmc":
            note = f"abc-bmc3 has no {proof.mode}"
            return Outcome("SKIP", "SKIP", "-", 0, note)
        (OUT / f"{proof.tag}.sby").write_text(
            sby_file(self.engine, proof), encoding="utf-8"
        )
        log = Path(f"{proof.tag}.log")
        began = time.monotonic_ns()
        rc = self._run_sby(proof, log)
        ended = time.monotonic_ns()
        combinational = "Does not work for combinational networks"
        if (
            self.engine == ABC
            and rc == SBY_ERROR
            and combinational in (OUT / log).read_text(encoding="utf-8")
        ):
            self.scan_warnings(log, skipped=True)
            note = "abc-bmc3 does not work for a combinational design"
            return Outcome("SKIP", "skip", str(rc), 0, note)
        self.scan_warnings(log)
        ms = (ended - began) // 1_000_000
        if rc == 0:
            return Outcome("PASS", "pass", str(rc), ms)
        if rc == SBY_FAIL:
            return Outcome("FAIL", "fail", str(rc), ms)
        note = f"sby exited with code {rc}, not a verdict (see {log})"
        return Outcome("ERROR", "error", str(rc), ms, note)

    def _run_sby(self, proof: Proof, log: Path) -> int:
        """Roda o sby sob o ``timeout``; 124 quando ele estoura."""
        command = ["timeout", self.timeout_s, tool("sby")]
        command += ["-f", f"{proof.tag}.sby"]
        with (OUT / log).open("w", encoding="utf-8") as handle:
            return subprocess.run(
                command,
                cwd=OUT,
                stdout=handle,
                stderr=subprocess.STDOUT,
                check=False,
            ).returncode

    def check(self, label: str, wanted: str, proof: Proof) -> None:
        """Prova e registra o resultado esperado."""
        self.expect(label, wanted, proof.tag, self.prove(proof))

    def prove_unit(self, unit: Unit, *rows: tuple[str, str, Proof]) -> None:
        """Sintetiza a netlist da unidade e roda as provas sobre ela."""
        self.netlist(unit)
        self.check_all(*rows)

    def check_all(self, *rows: tuple[str, str, Proof]) -> None:
        """Roda ``check`` para cada (rótulo, esperado, prova)."""
        for label, wanted, proof in rows:
            self.check(label, wanted, proof)

    def mutant(self, spec: Mutant) -> None:
        """Aplica o defeito numa cópia e exige que a prova falhe."""
        tag = f"mut_{spec.name}"
        copy = OUT / f"{tag}.vhd"
        with copy.open("w", encoding="utf-8") as handle:
            subprocess.run(
                [tool("sed"), spec.sed, str(spec.source)],
                stdout=handle,
                check=True,
            )
        if filecmp.cmp(spec.source, copy, shallow=False):
            print(f"mutant {spec.name}: the edit did not change the file")
            raise FormalError("a mutant edit changed nothing")
        self._mutant_netlist(spec, copy, tag)
        probes: tuple[str, ...] = ()
        if spec.probes:
            bank_proof = spec.props.name == "csr_bank_props.sv"
            probes = BANK_PROBES if bank_proof else IRQ_PROBES
        proof = Proof(
            f"{tag}.v",
            spec.props,
            spec.mode,
            spec.depth,
            spec.defines,
            tag,
            probes,
        )
        self.check(f"mutant {spec.name} is caught", "FAIL", proof)

    def _mutant_netlist(self, spec: Mutant, copy: Path, tag: str) -> None:
        """Monta a netlist do mutante conforme o ``kind`` dele."""
        csr = SRC / "Zicsr/csr_file.vhd"
        if spec.kind == "tree":
            self.netlist_tree(tag, spec.generics, (spec.source, copy))
        elif spec.kind == "core":
            self.core_netlist(tag, spec.generics, copy)
        elif spec.kind == "bank" and spec.source == BANK:
            unit = Unit(csr, spec.entity, tag, spec.generics, bank=copy)
            self.netlist(unit)
        elif spec.kind == "bank":
            self.netlist(Unit(copy, spec.entity, tag, spec.generics))
        else:
            unit = Unit(
                copy,
                spec.entity,
                tag,
                spec.generics,
                extra=spec.extra,
                replaces=spec.source,
                top=csr
                if spec.entity == "csr_file" and spec.source != csr
                else None,
            )
            self.netlist(unit)


def csr_file_proofs(formal: Formal) -> None:
    """Provas do banco de CSRs com a configuração padrão."""
    csr = SRC / "Zicsr/csr_file.vhd"
    props = FORMAL / "csr_file_props.sv"
    print("csr_file")
    formal.prove_unit(
        Unit(csr, "csr_file", "csr"),
        (
            "fixed bits, quiet CSRs, write-then-read, trap, reset (induction)",
            "PASS",
            Proof("csr.v", props, "prove", 6, "", "csr_safety"),
        ),
        (
            "mstatus: a trap saves MIE, MRET restores it (induction)",
            "PASS",
            Proof("csr.v", props, "prove", 6, "-DMSTATUS_MODE", "csr_mstatus"),
        ),
        (
            "cover: a trap with MIE set and an MRET are reachable",
            "PASS",
            Proof(
                "csr.v",
                props,
                "cover",
                12,
                "-DCOVER -DMSTATUS_MODE",
                "csr_cover_mstatus",
            ),
        ),
        (
            "cover: an mtvec write and a trap together with a commit",
            "PASS",
            Proof("csr.v", props, "cover", 12, "-DCOVER", "csr_cover"),
        ),
    )


def csr_bank_proofs(formal: Formal) -> None:
    """Prova de que nenhum endereço de CSR responde em dois bancos.

    Todos os bancos presentes (Zicntr, Zihpm e Sscofpmf), por sonda no
    vetor de reconhecimento do csr_file.
    """
    print("csr_file banks")
    props = FORMAL / "csr_bank_props.sv"
    formal.prove_unit(
        Unit(
            SRC / "Zicsr/csr_file.vhd",
            "csr_file",
            "csrb",
            (
                "-gisa_zicntr=true",
                "-gisa_zihpm=true",
                "-gisa_sscofpmf=true",
                "-gpriv_m_interrupts=true",
            ),
        ),
        (
            "no CSR address answers in two banks, over all 4096 addresses"
            " (induction)",
            "PASS",
            Proof(
                "csrb.v", props, "prove", 2, "", "csrb_safety", BANK_PROBES
            ),
        ),
        (
            "cover: each bank answers some address, and some address answers"
            " in none",
            "PASS",
            Proof(
                "csrb.v",
                props,
                "cover",
                2,
                "-DCOVER",
                "csrb_cover",
                BANK_PROBES,
            ),
        ),
    )


def trap_unit_proofs(formal: Formal) -> None:
    """Provas da unidade de traps, sem e com interrupção."""
    trap = SRC / "Zicsr/trap_unit.vhd"
    props = FORMAL / "trap_unit_props.sv"
    print("trap_unit")
    formal.prove_unit(
        Unit(trap, "trap_unit", "trap"),
        (
            "causes, mtval, MRET, ecall/ebreak/wfi, aligned accesses"
            " (induction)",
            "PASS",
            Proof("trap.v", props, "prove", 2, "", "trap_safety"),
        ),
        (
            "cover: every cause and MRET are reachable",
            "PASS",
            Proof("trap.v", props, "cover", 2, "-DCOVER", "trap_cover"),
        ),
        (
            "Zicclsm: misaligned in the main memory runs, outside it traps"
            " (induction)",
            "PASS",
            Proof(
                "trap.v", props, "prove", 2, "-DZICCLSM_ON", "trap_zicclsm_on"
            ),
        ),
    )
    formal.netlist(Unit(trap, "trap_unit", "trap_noea", ("-gcheck_ea=false",)))
    formal.check(
        "no address check: causes 4 and 6 never occur (induction)",
        "PASS",
        Proof(
            "trap_noea.v",
            props,
            "prove",
            2,
            "-DCHECK_EA_OFF",
            "trap_noea_safety",
        ),
    )
    formal.netlist(
        Unit(trap, "trap_unit", "trap_off", ("-gISA_ZICCLSM=false",))
    )
    formal.check(
        "no Zicclsm: every misaligned access traps (induction)",
        "PASS",
        Proof(
            "trap_off.v",
            props,
            "prove",
            2,
            "-DZICCLSM_OFF",
            "trap_zicclsm_off",
        ),
    )
    ext = formal.config_variant("ext_flash")
    formal.netlist(Unit(trap, "trap_unit", "trap_ext", config=ext))
    formal.check(
        "sdram map: misaligned in the flash and the SDRAM runs, elsewhere"
        " traps (induction)",
        "PASS",
        Proof(
            "trap_ext.v",
            props,
            "prove",
            2,
            "-DZICCLSM_ON -DEXT_FLASH",
            "trap_zicclsm_ext",
        ),
    )
    trap_irq_proofs(formal, props)
    trap_access_fault_proofs(formal, trap)


def trap_irq_proofs(formal: Formal, props: Path) -> None:
    """Provas da unidade de traps com uma interrupção a tomar."""
    print("trap_unit with an interrupt to take")
    formal.check_all(
        (
            "the interrupt is taken on a valid, advancing instruction that is"
            " not FENCE.I, wins over every exception and MRET, carries its"
            " cause and mtval 0 (induction)",
            "PASS",
            Proof("trap.v", props, "prove", 2, "-DIRQ", "trap_irq"),
        ),
        (
            "cover: an interrupt over ecall, over MRET, over an illegal"
            " instruction, over a misaligned jump and over a load, and a"
            " deferred FENCE.I are reachable",
            "PASS",
            Proof(
                "trap.v", props, "cover", 2, "-DIRQ -DCOVER", "trap_irq_cover"
            ),
        ),
    )


def trap_access_fault_proofs(formal: Formal, trap: Path) -> None:
    """Provas da unidade de traps com falhas de acesso."""
    print("trap_unit with access faults")
    props = FORMAL / "trap_af_props.sv"
    formal.prove_unit(
        Unit(trap, "trap_unit", "trap_af", ("-gpriv_access_faults=true",)),
        (
            "fetch fault is cause 1 with the PC and beats everything, a load"
            " or store the map refuses is cause 5 or 7 with the address,"
            " nothing else raises them (induction)",
            "PASS",
            Proof("trap_af.v", props, "prove", 2, "", "trap_af_safety"),
        ),
        (
            "cover: causes 1, 5 and 7, a fetch fault over an illegal"
            " instruction and a misaligned load fault are reachable",
            "PASS",
            Proof("trap_af.v", props, "cover", 2, "-DCOVER", "trap_af_cover"),
        ),
    )


def stage_mem_proofs(formal: Formal) -> None:
    """Provas do erro da porta externa como falha de acesso precisa."""
    print(
        "stage_mem: the error of the external port is a precise access fault"
    )
    mem = SRC / "core/stage_mem.vhd"
    props = FORMAL / "ext_error_props.sv"
    trap = (SRC / "Zicsr/trap_unit.vhd",)
    gens = ("-gpriv_access_faults=true", "-gflags_registered=true")
    formal.prove_unit(
        Unit(mem, "stage_mem", "mem_err", gens, extra=trap),
        (
            "an access that ends with ready and error raises cause 5 (load) or"
            " 7 (store) with mtval = the address, issued once to the external"
            " port and to no other memory; no fault without ready, without"
            " error or off the external port (induction)",
            "PASS",
            Proof("mem_err.v", props, "prove", 2, "", "mem_err_safety"),
        ),
        (
            "cover: a load fault, a store fault, a completed access without"
            " error, a wait and an ignored error are reachable",
            "PASS",
            Proof("mem_err.v", props, "cover", 2, "-DCOVER", "mem_err_cover"),
        ),
    )
    off = Unit(
        mem,
        "stage_mem",
        "mem_err_off",
        ("-gflags_registered=true",),
        extra=trap,
    )
    formal.netlist(off)
    formal.check(
        "without priv_access_faults the error is ignored and cause 5 never"
        " occurs (induction)",
        "PASS",
        Proof(
            "mem_err_off.v",
            props,
            "prove",
            2,
            "-DNO_FAULTS",
            "mem_err_off_safety",
        ),
    )


def decoder_proofs(formal: Formal) -> None:
    """Provas da fusão do muldiv e dos decodificadores Zimop/Zihint."""
    print("muldiv_fusion")
    fus_props = FORMAL / "muldiv_fusion_props.sv"
    # O registro espelha o último resultado completo das unidades, então
    # esta prova é limitada a partir do reset: a fusão só acerta na
    # regra e mostra o resultado completo da execução anterior.
    formal.prove_unit(
        Unit(SRC / "M/muldiv_fusion.vhd", "muldiv_fusion", "fus"),
        (
            "hit only on the same values, family and another operation; the"
            " record is the last full result (bounded, 10 cycles)",
            "PASS",
            Proof("fus.v", fus_props, "bmc", 10, "", "fus_safety"),
        ),
        (
            "cover: a hit in each family and the near misses are reachable",
            "PASS",
            Proof("fus.v", fus_props, "cover", 10, "-DCOVER", "fus_cover"),
        ),
    )
    hub_proofs(formal)
    decode_proofs(
        formal,
        (
            "zimop_decode",
            SRC / "Zimop/zimop_decode.vhd",
            FORMAL / "zimop_props.sv",
            "zim",
            (
                "exactly the 32 mop.r.n and the 8 mop.rr.n are claimed, they"
                " write rd and carry a zero-result ALU operation"
                " (induction)",
                "cover: a mop.r, a mop.rr and an unclaimed SYSTEM"
                " instruction are reachable",
            ),
        ),
    )
    decode_proofs(
        formal,
        (
            "zihintntl_decode",
            SRC / "Zihintntl/zihintntl_decode.vhd",
            FORMAL / "zihintntl_props.sv",
            "ntl",
            (
                "exactly the four ADD x0, x0, x2..x5 are claimed (induction)",
                "cover: a hint, an ADD with another rs2 and an ADD with a"
                " nonzero rd are reachable",
            ),
        ),
    )
    decode_proofs(
        formal,
        (
            "zihintpause_decode",
            SRC / "Zihintpause/zihintpause_decode.vhd",
            FORMAL / "zihintpause_props.sv",
            "pau",
            (
                "exactly the word 0x0100000F is claimed (induction)",
                "cover: pause and another FENCE are reachable",
            ),
        ),
    )


def hub_proofs(formal: Formal) -> None:
    """Prova de que dois decodificadores nunca reivindicam a instrução."""
    print("decode_hub")
    props = FORMAL / "decode_hub_props.sv"
    formal.prove_unit(
        Unit(
            SRC / "core/decode_hub.vhd",
            "decode_hub",
            "hub",
            HUB_EXTENSIONS,
            extra=HUB_SOURCES,
        ),
        (
            "no instruction is claimed by two decoders, with every extension"
            " that has one (induction)",
            "PASS",
            Proof("hub.v", props, "prove", 2, "", "hub_safety"),
        ),
        (
            "cover: each decoder claims something, and some word is claimed"
            " by none",
            "PASS",
            Proof("hub.v", props, "cover", 2, "-DCOVER", "hub_cover"),
        ),
    )


def decode_proofs(
    formal: Formal, spec: tuple[str, Path, Path, str, tuple[str, str]]
) -> None:
    """Prova de um decodificador: ``safety`` por indução e um cover.

    A netlist é a do envoltório ``tests/vhdl/<entidade>_wrap.vhd``, que
    expõe os campos do record como portas.
    """
    entity, vhdl, props, short, labels = spec
    print(entity)
    wrap = f"{entity}_wrap"
    formal.prove_unit(
        Unit(WRAPPERS / f"{wrap}.vhd", wrap, short, extra=(vhdl,)),
        (
            labels[0],
            "PASS",
            Proof(f"{short}.v", props, "prove", 2, "", f"{short}_safety"),
        ),
        (
            labels[1],
            "PASS",
            Proof(
                f"{short}.v", props, "cover", 2, "-DCOVER", f"{short}_cover"
            ),
        ),
    )


def counter_proofs(formal: Formal) -> None:
    """Provas do csr_file com Zicntr e com Zihpm."""
    csr = SRC / "Zicsr/csr_file.vhd"
    print("csr_file with Zicntr")
    cntr = FORMAL / "csr_cntr_props.sv"
    gens = ("-gisa_zicntr=true", "-gtick_cycles=3")
    # O estado dos contadores é interno à unidade que o counter64 já
    # prova, então esta prova é limitada a partir do reset: confere a
    # fiação (endereços, metades, caminho de escrita, legalidade).
    formal.prove_unit(
        Unit(csr, "csr_file", "csrc", gens),
        (
            "mcycle/minstret follow the 64-bit models, writes per half,"
            " read-only mirrors (bounded, 6 cycles)",
            "PASS",
            Proof("csrc.v", cntr, "bmc", 6, "", "csrc_safety"),
        ),
        (
            "cover: a write at the carry point and a write with a retire are"
            " reachable",
            "PASS",
            Proof("csrc.v", cntr, "cover", 12, "-DCOVER", "csrc_cover"),
        ),
    )
    hpm_proofs(formal, csr)


def hpm_proofs(formal: Formal, csr: Path) -> None:
    """Provas do csr_file com Zihpm.

    Os contadores dividem o counter64 já provado e os 29 índices dividem
    uma estrutura, então um índice simbólico vale por todos. As provas
    são limitadas a partir do reset: conferem a fiação (as cinco faixas,
    a seleção de evento, os bits de inibição, a largura, o caminho de
    escrita, a legalidade).
    """
    print("csr_file with Zihpm")
    props = FORMAL / "csr_hpm_props.sv"
    base = "-gisa_zihpm=true"
    formal.netlist(
        Unit(
            csr,
            "csr_file",
            "csrh29",
            (base, "-ghpm_counters=29", "-ghpm_width=33"),
        )
    )
    formal.check(
        "29 counters of 33 bits (the width is proven apart): every index"
        " exists, reads and writes follow the model, mirrors read-only"
        " (bounded, 4 cycles)",
        "PASS",
        Proof(
            "csrh29.v",
            props,
            "bmc",
            4,
            "-DNHPM=29 -DWIDTH=33",
            "csrh29_safety",
        ),
    )
    formal.prove_unit(
        Unit(
            csr,
            "csr_file",
            "csrh",
            (base, "-ghpm_counters=4", "-ghpm_width=64"),
        ),
        (
            "4 counters: indices past them read zero and ignore writes"
            " (bounded, 6 cycles)",
            "PASS",
            Proof("csrh.v", props, "bmc", 6, "-DNHPM=4", "csrh_safety"),
        ),
        (
            "cover: a count at the carry point, an inhibited event, a write"
            " with a count and a write past the counters are reachable",
            "PASS",
            Proof(
                "csrh.v", props, "cover", 12, "-DNHPM=4 -DCOVER", "csrh_cover"
            ),
        ),
    )
    hpm_width_proofs(formal, csr, props)


def hpm_width_proofs(formal: Formal, csr: Path, props: Path) -> None:
    """Provas do Zihpm com larguras que truncam ou zeram a contagem."""
    base = "-gisa_zihpm=true"
    formal.netlist(
        Unit(
            csr,
            "csr_file",
            "csrh2",
            (
                base,
                "-ghpm_counters=2",
                "-ghpm_width=40",
                "-gisa_zicntr=true",
                "-gtick_cycles=3",
            ),
        )
    )
    formal.check(
        "2 counters of 40 bits with Zicntr: mcycle/minstret own bits 0 and"
        " 2, the width truncates (bounded, 6 cycles)",
        "PASS",
        Proof(
            "csrh2.v",
            props,
            "bmc",
            6,
            "-DNHPM=2 -DWIDTH=40 -DHAS_CNTR",
            "csrh2_safety",
        ),
    )
    formal.netlist(
        Unit(
            csr,
            "csr_file",
            "csrh3",
            (base, "-ghpm_counters=5", "-ghpm_width=20"),
        )
    )
    formal.check(
        "5 counters of 20 bits: the low half truncates and the high half"
        " reads zero (bounded, 6 cycles)",
        "PASS",
        Proof(
            "csrh3.v", props, "bmc", 6, "-DNHPM=5 -DWIDTH=20", "csrh3_safety"
        ),
    )
    formal.netlist(
        Unit(
            csr,
            "csr_file",
            "csrh0",
            (base, "-ghpm_counters=3", "-ghpm_width=0"),
        )
    )
    formal.check(
        "width 0: no real counter, all 29 indices read zero (bounded, 6"
        " cycles)",
        "PASS",
        Proof(
            "csrh0.v", props, "bmc", 6, "-DNHPM=3 -DWIDTH=0", "csrh0_safety"
        ),
    )


def csr_irq_proofs(formal: Formal) -> None:
    """Provas do csr_file com interrupções, por sondas.

    O modelo guarda os bits de máscara de mie, MIE e MPIE de mstatus e o
    mtvec, que são registradores da unidade. A invariante de que o
    modelo é o registrador usa sondas, então as provas são por indução.
    """
    csr = SRC / "Zicsr/csr_file.vhd"
    print("csr_file with interrupts")
    props = FORMAL / "csr_irq_props.sv"
    formal.prove_unit(
        Unit(csr, "csr_file", "csri", ("-gpriv_m_interrupts=true",)),
        (
            "mip reads the three lines, mie keeps bits 3, 7 and 11, a write to"
            " mip changes nothing, pending is lines and mask, take needs MIE,"
            " the cause has the priority external, software, timer, mtvec"
            " keeps BASE and MODE (induction)",
            "PASS",
            Proof("csri.v", props, "prove", 4, "", "csri_safety", IRQ_PROBES),
        ),
        (
            "the same properties, bounded from reset (bounded, 6 cycles; the"
            " only form the abc-bmc3 engine answers)",
            "PASS",
            Proof("csri.v", props, "bmc", 6, "", "csri_bounded", IRQ_PROBES),
        ),
        (
            "cover: a pending timer alone, a mie write setting MTIE and a"
            " write"
            " to mip are reachable",
            "PASS",
            Proof(
                "csri.v",
                props,
                "cover",
                12,
                "-DCOVER",
                "csri_cover",
                IRQ_PROBES,
            ),
        ),
    )
    formal.netlist(
        Unit(csr, "csr_file", "csrio", ("-gpriv_m_interrupts=false",))
    )
    formal.check(
        "without the generic the lines are ignored: mip and mie read zero,"
        " writes change nothing, pending is 0 (induction)",
        "PASS",
        Proof(
            "csrio.v", props, "prove", 4, "-DOFF", "csrio_safety", IRQ_PROBES
        ),
    )


def csr_time_ofp_proofs(formal: Formal) -> None:
    """Provas do csr_file com time_external e com Sscofpmf."""
    csr = SRC / "Zicsr/csr_file.vhd"
    print("csr_file with time_external")
    props = FORMAL / "csr_time_props.sv"
    gens = ("-gisa_zicntr=true", "-gtime_external=true")
    formal.prove_unit(
        Unit(csr, "csr_file", "csrt", gens),
        (
            "time and timeh read the halves of the mtime port, a write to them"
            " is illegal and a read is not (bounded, 4 cycles)",
            "PASS",
            Proof("csrt.v", props, "bmc", 4, "", "csrt_safety"),
        ),
        (
            "cover: a read of timeh with a nonzero mtime and a write to time"
            " are reachable",
            "PASS",
            Proof("csrt.v", props, "cover", 6, "-DCOVER", "csrt_cover"),
        ),
    )
    print("csr_file with Sscofpmf")
    props = FORMAL / "csr_ofp_props.sv"
    formal.prove_unit(
        Unit(
            csr,
            "csr_file",
            "csrof",
            (
                "-gisa_zihpm=true",
                "-ghpm_counters=2",
                "-ghpm_width=3",
                "-gpriv_m_interrupts=true",
                "-gisa_sscofpmf=true",
            ),
        ),
        (
            "OF, MINH, LCOFIP and LCOFIE follow the model: the overflow sets"
            " OF"
            " and, with OF clear, LCOFIP; the timer goes before LCOFI; a"
            " counter past the real ones reads zero (bounded, 10 cycles)",
            "PASS",
            Proof(
                "csrof.v",
                props,
                "bmc",
                10,
                "-DNHPM=2 -DWIDTH=3",
                "csrof_safety",
            ),
        ),
        (
            "cover: an overflow with OF clear and with OF set, a pending LCOFI"
            " taken, both pending, OF and LCOFIP cleared by software, an event"
            " ignored because MINH is set are reachable",
            "PASS",
            Proof(
                "csrof.v",
                props,
                "cover",
                14,
                "-DNHPM=2 -DWIDTH=3 -DCOVER",
                "csrof_cover",
            ),
        ),
    )


def stage_ex_proofs(formal: Formal) -> None:
    """Provas do stage_ex com interrupções, sobre a árvore de fontes."""
    print("stage_ex with interrupts")
    props = FORMAL / "stage_ex_irq_props.sv"
    gens = ("-gisa_zicsr=true", "-gpriv_m_interrupts=true")
    formal.netlist_tree("stage_irq", gens)
    formal.check_all(
        (
            "an interrupt aborts the instruction in EX: mepc is its address,"
            " mcause its cause and line, MIE 0 and MPIE 1, the next PC is BASE"
            " or the vector, an aborted CSR access changes nothing"
            " (induction)",
            "PASS",
            Proof("stage_irq.v", props, "prove", 6, "", "stage_irq_safety"),
        ),
        (
            "cover: the aborts of an ADDI and of CSR accesses to mscratch, mie"
            " and mtvec, and the vectored mode, are reachable",
            "PASS",
            Proof(
                "stage_irq.v", props, "cover", 14, "-DCOVER", "stage_irq_cover"
            ),
        ),
    )


def zicond_proofs(formal: Formal) -> None:
    """Provas da unidade e do decodificador Zicond."""
    print("zicond_unit")
    props = FORMAL / "zicond_props.sv"
    formal.prove_unit(
        Unit(SRC / "Zicond/zicond_unit.vhd", "zicond_unit", "zc"),
        (
            "czero.eqz and czero.nez give zero or rs1 by the condition of rs2,"
            " no other code is claimed (induction)",
            "PASS",
            Proof("zc.v", props, "prove", 2, "", "zc_safety"),
        ),
        (
            "cover: both instructions, both outcomes and an unclaimed code are"
            " reachable",
            "PASS",
            Proof("zc.v", props, "cover", 2, "-DCOVER", "zc_cover"),
        ),
    )
    print("zicond_decode")
    props = FORMAL / "zicond_decode_props.sv"
    zdec = SRC / "Zicond/zicond_decode.vhd"
    formal.prove_unit(
        Unit(zdec, "zicond_decode", "zd"),
        (
            "exactly opcode 0110011, funct7 0000111 and funct3 101 or 111 are"
            " claimed, with their codes (induction)",
            "PASS",
            Proof("zd.v", props, "prove", 2, "", "zd_safety"),
        ),
        (
            "cover: both claims and the near misses are reachable",
            "PASS",
            Proof("zd.v", props, "cover", 2, "-DCOVER", "zd_cover"),
        ),
    )


def trace_proofs(formal: Formal) -> None:
    """Provas do registro de retirada: a montagem e o caminho até WB."""
    pkg = (SRC / "trace/trace_pkg.vhd",)
    print("trace_retire")
    props = FORMAL / "trace_retire_props.sv"
    retire = SRC / "trace/trace_retire.vhd"
    formal.prove_unit(
        Unit(retire, "trace_retire", "tr", extra=pkg),
        (
            "trap and valid never together, zero for what the instruction"
            " does not use, mask and data of loads and stores, also across a"
            " word (induction)",
            "PASS",
            Proof("tr.v", props, "prove", 2, "", "tr_safety"),
        ),
        (
            "cover: a load and a store across a word, a write to x0, a CSR"
            " read and a trap are reachable",
            "PASS",
            Proof("tr.v", props, "cover", 2, "-DCOVER", "tr_cover"),
        ),
    )
    print("trace_pipe")
    props = FORMAL / "trace_pipe_props.sv"
    pipe = SRC / "trace/trace_pipe.vhd"
    formal.prove_unit(
        Unit(pipe, "trace_pipe", "tp", extra=pkg),
        (
            "the data in WB follows the pipeline enables, intr marks the"
            " first after a trap and the exception pulse lasts one cycle"
            " (bounded, 8 cycles)",
            "PASS",
            Proof("tp.v", props, "bmc", 8, "", "tp_safety"),
        ),
        (
            "cover: the pulse of a stalled MEM exception, a marked"
            " instruction and a stalled EX exception are reachable",
            "PASS",
            Proof("tp.v", props, "cover", 10, "-DCOVER", "tp_cover"),
        ),
    )


def core_alu_proofs(formal: Formal) -> None:
    """Provas do o_trap_take do core inteiro e da ALU."""
    print("core: o_trap_take")
    props = FORMAL / "core_trap_take_props.sv"
    formal.core_netlist("core_take", ("-gisa_zicsr=true",), None)
    formal.check_all(
        (
            "Zicsr: o_trap stays low, a take retires nothing and never repeats"
            " in the next cycle (bounded, 10 cycles)",
            "PASS",
            Proof("core_take.v", props, "bmc", 10, "", "core_take_safety"),
        ),
        (
            "cover: a take is reachable",
            "PASS",
            Proof(
                "core_take.v", props, "cover", 12, "-DCOVER", "core_take_cover"
            ),
        ),
    )
    print("alu")
    props = FORMAL / "alu_props.sv"
    formal.prove_unit(
        Unit(SRC / "I-E/alu.vhd", "alu", "alu"),
        (
            "the data result and the branch flag are the plain operators for"
            " every operation (equivalence)",
            "PASS",
            Proof("alu.v", props, "prove", 2, "", "alu_safety"),
        ),
        (
            "cover: the arithmetic shift, the sign-crossing comparisons, JALR"
            " and the branches are reachable",
            "PASS",
            Proof("alu.v", props, "cover", 2, "-DCOVER", "alu_cover"),
        ),
    )


def read_engine() -> str:
    """Lê FORMAL_ENGINE e recusa um valor desconhecido."""
    engine = os.environ.get("FORMAL_ENGINE", "bitwuzla")
    if engine not in ENGINES:
        print(
            "FORMAL_ENGINE must be yices, bitwuzla or abc-bmc3,"
            f" not '{engine}'",
            file=sys.stderr,
        )
        sys.exit(2)
    return engine


def run(formal: Formal) -> None:
    """Roda todas as provas e os mutantes."""
    csr_file_proofs(formal)
    csr_bank_proofs(formal)
    trap_unit_proofs(formal)
    stage_mem_proofs(formal)
    decoder_proofs(formal)
    counter_proofs(formal)
    csr_irq_proofs(formal)
    csr_time_ofp_proofs(formal)
    stage_ex_proofs(formal)
    zicond_proofs(formal)
    core_alu_proofs(formal)
    trace_proofs(formal)
    for spec in load_mutants():
        formal.mutant(spec)


def scan_only(args: list[str]) -> None:
    """Modo ``--scan <log> [skipped]``: varre um log e sai com 1.

    É o que os testes da guarda (formal/check_aggregate.py) chamam,
    com o engine em FORMAL_ENGINE.
    """
    formal = Formal(read_engine(), "0")
    formal.scan_warnings(Path(args[0]).resolve(), args[1:] == ["skipped"])
    sys.exit(1 if formal.warnings else 0)


def main() -> None:
    """Prepara build/formal, roda tudo e sai com 1 se algo falhou."""
    leave_virtualenv()
    if sys.argv[1:2] == ["--scan"]:
        scan_only(sys.argv[2:])
    engine = read_engine()
    config = os.environ.get("CONFIG_FILE")
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    warnings_file = OUT / "warnings.txt"
    formal = Formal(
        engine,
        os.environ.get("FORMAL_TIMEOUT", "900"),
        Path(config) if config else None,
        warnings_file,
    )
    formal.results.write_text("", encoding="utf-8")
    warnings_file.write_text("", encoding="utf-8")
    try:
        run(formal)
    except FormalError as error:
        print(f"formal: {error}", file=sys.stderr)
        sys.exit(1)
    if formal.warnings:
        print(
            f"formal: {len(formal.warnings)} warning(s) found; a warning"
            " is an error (see above)"
        )
        formal.fail = True
    if formal.fail:
        print("formal: FAILED (logs in build/formal)")
        sys.exit(1)
    print("formal: all expectations met")


if __name__ == "__main__":
    main()
