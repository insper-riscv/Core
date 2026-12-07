#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Testes do formal/aggregate.py e da guarda de warnings do run.py.

Os casos do agregador escrevem arquivos result-<engine>.tsv numa pasta
temporária e conferem o código de saída. Os casos da guarda escrevem uma
linha de log e conferem se ``formal/run.py --scan`` acha warning.
Roda da raiz do repositório::

    uv run --script formal/check_aggregate.py
"""

import os
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

HERE = Path(__file__).resolve().parent
AGGREGATE = HERE / "aggregate.py"
RUN = HERE / "run.py"
# Prefixo das linhas de log do SymbiYosys e a mensagem do ABC (clock).
SBY3 = "SBY 12:00:03 [safety] "
UNDRIVEN_CLK = "Warning: Treating undriven bit props.\\clk like $anyseq"
COMBINATIONAL = f"{SBY3}engine_0: Warning: The network is combinational."
WIRE = "Warning: Wire props.\\x is used but has no driver."

Rows = list[tuple[str, str, str]]


def row(proof: str, wanted: str, verdict: str) -> str:
    """Retorne uma linha de arquivo de resultado, por tabulação."""
    return f"{proof}\t{wanted}\t{verdict}\t0\t10\tlabel of {proof}\n"


@dataclass(frozen=True)
class Scan:
    """Engine, nome do log e se a prova foi pulada, para a guarda."""

    engine: str = "bitwuzla"
    log: str = "guard.log"
    skipped: bool = False


@dataclass
class Suite:
    """Pasta de trabalho e contagem de casos que falharam."""

    work: Path
    failures: int = 0

    def case(self, name: str, wanted: int, results: dict[str, Rows]) -> None:
        """Escreva os resultados do caso, rode o agregador e confira."""
        folder = self.work / name
        folder.mkdir()
        for engine, rows in results.items():
            text = "".join(row(*each) for each in rows)
            (folder / f"result-{engine}.tsv").write_text(
                text, encoding="utf-8"
            )
        done = subprocess.run(
            [sys.executable, str(AGGREGATE), str(folder)],
            capture_output=True,
            text=True,
            check=False,
        )
        if done.returncode == wanted:
            print(f"ok    {name}")
            return
        print(f"WRONG {name}: exit {done.returncode}, wanted {wanted}")
        print(done.stdout + done.stderr, end="")
        self.failures += 1

    def guard(
        self,
        wanted: str,
        line: str,
        what: str,
        scan: Scan = Scan(),
    ) -> None:
        """Rode a guarda sobre uma linha de log e veja o warning."""
        path = self.work / scan.log
        path.write_text(line + "\n", encoding="utf-8")
        command = ["uv", "run", "--script", str(RUN), "--scan", str(path)]
        if scan.skipped:
            command.append("skipped")
        done = subprocess.run(
            command,
            capture_output=True,
            text=True,
            check=False,
            env={**os.environ, "FORMAL_ENGINE": scan.engine},
        )
        found = done.stdout + done.stderr
        found = found.rstrip("\n")
        if wanted == "warn":
            good = bool(found) and done.returncode == 1
        else:
            good = not found and done.returncode == 0
        if good:
            print(f"ok    guard: {what}")
            return
        print(f"WRONG guard: {what} (wanted {wanted}, found '{found}')")
        self.failures += 1


def run_cases(suite: Suite) -> None:
    """Rode todos os casos de agregação entre engines."""
    safe = ("p1", "pass", "pass")
    caught = ("m1", "fail", "fail")
    suite.case(
        "every engine agrees with what is wanted",
        0,
        {"yices": [safe, caught], "bitwuzla": [safe, caught]},
    )
    suite.case(
        "an engine with an error does not stop another from deciding",
        0,
        {
            "bitwuzla": [safe, caught],
            "yices": [("p1", "pass", "error"), ("m1", "fail", "error")],
        },
    )
    suite.case(
        "a skip is not an answer, and the other engine decides",
        0,
        {
            "bitwuzla": [safe, ("c1", "pass", "pass")],
            "abc-bmc3": [safe, ("c1", "pass", "skip")],
        },
    )
    suite.case(
        "one engine says pass and another says fail",
        1,
        {"bitwuzla": [safe], "yices": [("p1", "pass", "fail")]},
    )
    suite.case(
        "no engine answered a proof",
        1,
        {
            "bitwuzla": [("p1", "pass", "error")],
            "abc-bmc3": [("p1", "pass", "skip")],
        },
    )
    suite.case(
        "the only engine is broken",
        1,
        {"yices": [("p1", "pass", "error"), ("m1", "fail", "error")]},
    )
    suite.case(
        "the engines agree on pass where fail is wanted",
        1,
        {
            "bitwuzla": [("m1", "fail", "pass")],
            "yices": [("m1", "fail", "pass")],
        },
    )
    suite.case(
        "an engine that lacks a proof leaves it to the others",
        0,
        {"bitwuzla": [safe, ("p2", "pass", "pass")], "yices": [safe]},
    )
    suite.case("no result file at all", 1, {})


def run_guard_summary_cases(suite: Suite) -> None:
    """Rode os casos da guarda sobre logs do GHDL e do Yosys."""
    line = "/w/src/common/src/counter64.vhd:3:8:warning: "
    line += 'entity "counter64" was also defined in file [-Wlibrary]'
    suite.guard("warn", line, "a warning of GHDL", Scan(log="guard.ghdl.log"))
    line = "src/common/src/mux_tree.vhd:9:9:warning: "
    line += 'no assignment for offsets 0:0 of signal "mux_levels"'
    suite.guard("warn", line, "an injected warning of GHDL")
    line = "SBY 12:00:01 [mut_x] base: Warning: "
    line += "Wire props.\\x is used but has no driver."
    suite.guard("warn", line, "a warning of Yosys in the log of SymbiYosys")
    suite.guard("warn", "WARNING: something", "the word in capitals")
    suite.guard(
        "warn",
        "Warnings: 2 unique messages, 2 total",
        "a summary of Yosys with a count above zero",
    )
    suite.guard(
        "clean",
        "Warnings: 0 unique messages, 0 total",
        "a summary of Yosys with a count of zero",
    )
    suite.guard(
        "clean",
        "reading formal/no_warnings.sv",
        "a file name that contains the word",
    )
    suite.guard(
        "clean",
        "assert property warning_count passed",
        "a name that contains the word",
    )


def run_guard_abc_cases(suite: Suite) -> None:
    """Rode os casos da guarda sobre as mensagens do ABC."""
    suite.guard(
        "warn",
        f"{SBY3}aig: {UNDRIVEN_CLK}.",
        "the clock as an undriven bit, in the abc-bmc3 engine",
        Scan("abc-bmc3"),
    )
    line = f"{SBY3}aig: Warning: Treating a total of 7 undriven bits"
    line += " in props like $anyseq."
    suite.guard(
        "warn",
        line,
        "the count of undriven bits, in the abc-bmc3 engine",
        Scan("abc-bmc3"),
    )
    line = f"{SBY3}engine_0: Warning: The last 2 outputs are "
    line += "interpreted as constraints."
    suite.guard(
        "clean",
        line,
        "an ABC message about constraints, in the abc-bmc3 engine",
        Scan("abc-bmc3"),
    )
    for engine in ("yices", "bitwuzla"):
        suite.guard(
            "warn",
            f"{SBY3}aig: {UNDRIVEN_CLK}.",
            f"the same ABC message in {engine}",
            Scan(engine),
        )
    suite.guard(
        "warn",
        f"{SBY3}base: {WIRE}",
        "any other warning, in the abc-bmc3 engine",
        Scan("abc-bmc3"),
    )
    suite.guard(
        "warn",
        f"aig: {UNDRIVEN_CLK}.",
        "an ABC message in a GHDL log of the abc-bmc3 engine",
        Scan("abc-bmc3", "guard.ghdl.log"),
    )
    suite.guard(
        "warn",
        COMBINATIONAL,
        "the combinational message of ABC, outside a skipped proof",
        Scan("abc-bmc3"),
    )
    suite.guard(
        "clean",
        COMBINATIONAL,
        "the combinational message of ABC, in a skipped proof",
        Scan("abc-bmc3", skipped=True),
    )
    suite.guard(
        "clean",
        "SBY 12:00:02 [safety] summary: engine_0 (smtbmc bitwuzla)"
        " returned pass",
        "an ordinary line",
    )


def main() -> int:
    """Rode todos os casos e devolva 1 se algum falhar."""
    with tempfile.TemporaryDirectory() as folder:
        suite = Suite(Path(folder))
        run_cases(suite)
        run_guard_summary_cases(suite)
        run_guard_abc_cases(suite)
    if suite.failures == 0:
        print("aggregate: all tests passed")
        return 0
    print(f"aggregate: {suite.failures} test(s) failed")
    return 1


if __name__ == "__main__":
    sys.exit(main())
