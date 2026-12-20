"""Executa os testes cocotb listados em tests.json."""

import argparse
import json
import os
import re
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor, as_completed
from pathlib import Path
from typing import Any

# O cocotb 2.0 separou a API de execução de testes em Python do pacote
# principal para o cocotb-tools, importado como cocotb_tools.runner. O
# requirements.txt deste repositório puxa o cocotb sem versão fixa, que
# agora resolve para 2.x, então o import antigo `cocotb.runner` falha.
# Veja o módulo sim_runner do insper-riscv/Tools para a mesma migração.
from cocotb_tools.check_results import get_results
from cocotb_tools.runner import get_runner


def _build_dir(tests_root: Path, test_module: str, toplevel: str) -> Path:
    """Devolve o diretório de build de um teste, criado se faltar.

    Cada entrada do tests.json tem o seu, para rodarem ao mesmo tempo:
    ``TEST_ENTRY`` dá o nome dela, e sem ele vale o do topo.

    Parameters
    ----------
    tests_root : pathlib.Path
        Diretório raiz dos testes.
    test_module : str
        Nome do módulo cocotb do teste.
    toplevel : str
        Nome da entidade de topo.

    Returns
    -------
    pathlib.Path
        Diretório de build do teste.
    """
    if ".entities." in test_module:
        group = "entities"
    elif ".instructions." in test_module:
        group = "instructions"
    else:
        group = "misc"
    leaf = os.environ.get("TEST_ENTRY", toplevel)
    build_dir = tests_root / "python/sim_build" / group / leaf
    build_dir.mkdir(parents=True, exist_ok=True)
    return build_dir


def _with_trace(package: Path, written: Path) -> None:
    """Copia um config_pkg com ``DBG_TRACE`` ligado.

    Parameters
    ----------
    package : pathlib.Path
        O pacote do teste.
    written : pathlib.Path
        A cópia.

    Raises
    ------
    ValueError
        Se o pacote não declara ``DBG_TRACE``.
    """
    text, count = re.subn(
        r"^( +constant DBG_TRACE +: +boolean +:= )\w+;",
        r"\g<1>true;",
        package.read_text(encoding="utf-8"),
        flags=re.MULTILINE,
    )
    if count != 1:
        raise ValueError(f"{package}: DBG_TRACE not found")
    written.write_text(text, encoding="utf-8")


def _checked_against_rvfi(
    config: dict[str, Any], repo_root: Path, build_dir: Path
) -> dict[str, Any]:
    """Liga a conferência da RHTI contra o RVFI num teste do núcleo.

    Todo teste que roda o ``core`` ganha um config_pkg com
    ``DBG_TRACE``, o generic ``rvfi_trace`` e ``CHECK_RHTI``. O
    ``trace_off`` confere o núcleo sem o trace e fica como está.

    Parameters
    ----------
    config : dict
        Entrada do tests.json.
    repo_root : pathlib.Path
        Raiz do repositório.
    build_dir : pathlib.Path
        Diretório do teste, que recebe o config_pkg.

    Returns
    -------
    dict
        A entrada a rodar.
    """
    module = str(config["test_module"])
    if config["toplevel"] != "core" or module.endswith(".trace_off"):
        return config
    package = build_dir / "config_pkg.vhd"
    sources: list[str] = []
    for source in config["sources"]:
        if not source.endswith("/config_pkg.vhd"):
            sources.append(source)
            continue
        _with_trace(repo_root / source, package)
        sources.append(str(package))
    return config | {
        "sources": sources,
        "parameters": config.get("parameters", {}) | {"rvfi_trace": True},
        "env": config.get("env", {}) | {"CHECK_RHTI": "1"},
    }


def _resolve_parameter(value: bool | int | str, repo_root: Path) -> str:
    """Transforma um generic do tests.json no texto que o simulador usa.

    Um texto que nomeia um arquivo existente vira o caminho absoluto
    dele, procurando primeiro no diretório atual e depois na raiz do
    repositório. Todo o resto fica como veio, para as opções que não
    são caminho.

    Parameters
    ----------
    value : bool or int or str
        Valor do generic como lido do tests.json.
    repo_root : pathlib.Path
        Raiz do repositório.

    Returns
    -------
    str
        Texto entregue ao simulador.
    """
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    for candidate in (Path(value), repo_root / value):
        if candidate.exists():
            return str(candidate.resolve())
    return value


def run_cocotb_test(
    toplevel: str,
    sources: list[str],
    test_module: str,
    parameters: dict[str, bool | int | str] | None = None,
    env: dict[str, str] | None = None,
    **simulator_args: list[str],
) -> None:
    """Compila uma entidade de topo e roda um módulo cocotb nela.

    Os argumentos do simulador vêm por nome: build_args vai para a
    compilação e test_args para a execução.

    Parameters
    ----------
    toplevel : str
        Nome da entidade de topo.
    sources : list
        Fontes VHDL, relativas à raiz do repositório.
    test_module : str
        Nome do módulo cocotb a rodar.
    parameters : dict or None
        Generics da entidade de topo.
    env : dict or None
        Variáveis de ambiente dos testes cocotb.
    **simulator_args : list
        Argumentos build_args e test_args do simulador.

    Raises
    ------
    TypeError
        Se vier um argumento do simulador desconhecido.
    RuntimeError
        Se algum teste cocotb falhar.
    """
    unknown = simulator_args.keys() - {"build_args", "test_args"}
    if unknown:
        raise TypeError(f"unknown simulator arguments: {sorted(unknown)}")
    tests_root = Path(__file__).resolve().parents[1]
    repo_root = Path(__file__).resolve().parents[2]
    sys.path.append(str(repo_root))

    runner = get_runner(os.getenv("SIM", "ghdl"))
    build_dir = _build_dir(tests_root, test_module, toplevel)
    runner.build(
        vhdl_sources=[repo_root / src for src in sources],
        hdl_toplevel=toplevel,
        always=True,
        build_dir=build_dir,
        parameters={
            key: _resolve_parameter(value, repo_root)
            for key, value in (parameters or {}).items()
        },
        build_args=simulator_args.get("build_args") or [],
    )

    wave_file = build_dir / "waves.ghw"
    results_xml = runner.test(
        hdl_toplevel=toplevel,
        hdl_toplevel_lang="vhdl",
        test_module=test_module,
        build_dir=build_dir,
        plusargs=[f"--wave={wave_file}"],
        extra_env=env or {},
        test_args=simulator_args.get("test_args") or [],
    )

    print(f"Waves: {wave_file} (gerado)")

    # runner.test() volta normalmente quando um teste cocotb falha; as
    # falhas só aparecem no results.xml
    total, failed = get_results(results_xml)
    if failed:
        raise RuntimeError(f"{failed} of {total} cocotb tests failed")


_OPT_OUT_KEYS = ("skip", "skip_reason")


def _load_configs(json_path: Path) -> dict[str, dict[str, Any]]:
    """Lê o tests.json, saindo com mensagem se ele for inutilizável.

    Parameters
    ----------
    json_path : pathlib.Path
        Caminho do tests.json.

    Returns
    -------
    dict
        Configurações dos testes, por nome.
    """
    try:
        with json_path.open(encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        print(f"Erro: Arquivo de configuração '{json_path}' não encontrado.")
        sys.exit(1)
    except json.JSONDecodeError:
        print(f"Erro: O arquivo JSON '{json_path}' está mal formatado.")
        sys.exit(1)


def _run_config(name: str, config: dict[str, Any]) -> None:
    """Roda uma entrada do tests.json, sem as chaves de exclusão.

    Parameters
    ----------
    name : str
        Nome da entrada no tests.json.
    config : dict
        Entrada do tests.json.
    """
    tests_root = Path(__file__).resolve().parents[1]
    os.environ["TEST_ENTRY"] = name
    build_dir = _build_dir(
        tests_root, config["test_module"], config["toplevel"]
    )
    config = _checked_against_rvfi(config, tests_root.parent, build_dir)
    run_cocotb_test(
        **{k: v for k, v in config.items() if k not in _OPT_OUT_KEYS}
    )


def _run_alone(name: str, config: dict[str, Any]) -> tuple[str, bool, str]:
    """Roda uma entrada num processo do pool e junta a saída dela.

    A saída do processo, e a do simulador que ele chama, vai para um
    arquivo na pasta do teste.

    Parameters
    ----------
    name : str
        Nome da entrada no tests.json.
    config : dict
        Entrada do tests.json.

    Returns
    -------
    tuple[str, bool, str]
        O nome, se o teste falhou e a saída dele.
    """
    tests_root = Path(__file__).resolve().parents[1]
    log = tests_root / "python/sim_build" / f"{name}.log"
    log.parent.mkdir(parents=True, exist_ok=True)
    sys.stdout.flush()
    saved = os.dup(1), os.dup(2)
    failed = False
    with log.open("w", encoding="utf-8") as handle:
        os.dup2(handle.fileno(), 1)
        os.dup2(handle.fileno(), 2)
        try:
            _run_config(name, config)
        except (RuntimeError, OSError, subprocess.SubprocessError) as error:
            failed = True
            print(error)
        finally:
            sys.stdout.flush()
            sys.stderr.flush()
            for target, original in enumerate(saved, 1):
                os.dup2(original, target)
                os.close(original)
    return name, failed, log.read_text(encoding="utf-8", errors="replace")


def _run_all(configs: dict[str, dict[str, Any]]) -> None:
    """Roda toda entrada do tests.json que não foi excluída.

    "skip"/"skip_reason": exclusão no nível da configuração (não uma
    remoção) para um teste sabidamente quebrado por motivo alheio à
    mudança em teste agora, no mesmo espírito dos arquivos .off da
    suíte asm/c, adaptado ao tests.json único desta suíte em vez de um
    arquivo por teste. Só é pulado na varredura "all"; rodá-lo pelo
    nome (`runner.py <nome>`) ainda o executa, por exemplo para
    conferir se uma correção resolveu o problema.

    As entradas rodam ao mesmo tempo, uma por processador ou o número
    de ``TEST_JOBS``, e a saída de cada uma é impressa quando termina.

    Parameters
    ----------
    configs : dict
        Entradas do tests.json, por nome.
    """
    print("Executando TODOS os testes definidos em tests.json...")
    selected: list[str] = []
    for name, config in configs.items():
        if config.get("skip"):
            reason = config.get("skip_reason", "no reason given")
            print(f"\n{'=' * 20} PULANDO TESTE: {name.upper()} {'=' * 20}")
            print(f"[SKIP] {reason}")
            continue
        selected.append(name)
    jobs = int(os.environ.get("TEST_JOBS", "0")) or os.cpu_count() or 1
    failures: list[str] = []
    with ProcessPoolExecutor(max_workers=jobs) as pool:
        running = [pool.submit(_run_alone, n, configs[n]) for n in selected]
        for done in as_completed(running):
            name, failed, output = done.result()
            print(f"\n{'=' * 20} TESTE: {name.upper()} {'=' * 20}")
            print(output, end="")
            if failed:
                failures.append(name)
                print(f"[ERRO] O teste '{name}' falhou")
            sys.stdout.flush()
    print("\nTodos os testes foram executados.")
    if failures:
        print(
            f"[ERRO] {len(failures)} teste(s) falharam: {', '.join(failures)}"
        )
        sys.exit(1)


def _run_named(configs: dict[str, dict[str, Any]], test_name: str) -> None:
    """Roda a entrada test_name, mesmo se marcada como skip.

    Parameters
    ----------
    configs : dict
        Entradas do tests.json, por nome.
    test_name : str
        Nome da entrada a rodar.
    """
    print(f"Executando teste específico: {test_name}")
    config = configs[test_name]
    if config.get("skip"):
        print(
            f"[AVISO] '{test_name}' está marcado como skip "
            f"({config.get('skip_reason', 'no reason given')}) -- "
            f"rodando mesmo assim, por ter sido pedido explicitamente."
        )
    _run_config(test_name, config)
    print(f"\nTeste {test_name} finalizado.")


def main() -> None:
    """Roda os testes de entidade listados no tests.json."""
    tests_root = Path(__file__).resolve().parents[1]
    configs = _load_configs(tests_root / "python/tests.json")

    parser = argparse.ArgumentParser(
        description="Runner de Testes Cocotb para o projeto RV32I"
    )
    parser.add_argument(
        "test_name",
        nargs="?",
        default="all",
        help=(
            "Nome do teste a ser executado. Opções: "
            f"{[*list(configs.keys()), 'all']}"
        ),
    )
    args = parser.parse_args()

    if args.test_name == "all":
        _run_all(configs)
    elif args.test_name in configs:
        _run_named(configs, args.test_name)
    else:
        print(f"Erro: Teste '{args.test_name}' não encontrado em tests.json.")
        print(f"Opções disponíveis: {[*list(configs.keys()), 'all']}")
        sys.exit(1)


if __name__ == "__main__":
    main()
