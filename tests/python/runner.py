"""Executa os testes cocotb listados em tests.json."""

import argparse
import json
import os
import subprocess
import sys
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
    name = test_module.rsplit(".", maxsplit=1)[-1]
    leaf = name if group == "instructions" else toplevel
    build_dir = tests_root / "python/sim_build" / group / leaf
    build_dir.mkdir(parents=True, exist_ok=True)
    return build_dir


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


def _run_config(config: dict[str, Any]) -> None:
    """Roda uma entrada do tests.json, sem as chaves de exclusão.

    Parameters
    ----------
    config : dict
        Entrada do tests.json.
    """
    run_cocotb_test(
        **{k: v for k, v in config.items() if k not in _OPT_OUT_KEYS}
    )


def _run_all(configs: dict[str, dict[str, Any]]) -> None:
    """Roda toda entrada do tests.json que não foi excluída.

    "skip"/"skip_reason": exclusão no nível da configuração (não uma
    remoção) para um teste sabidamente quebrado por motivo alheio à
    mudança em teste agora, no mesmo espírito dos arquivos .off da
    suíte asm/c, adaptado ao tests.json único desta suíte em vez de um
    arquivo por teste. Só é pulado na varredura "all"; rodá-lo pelo
    nome (`runner.py <nome>`) ainda o executa, por exemplo para
    conferir se uma correção resolveu o problema.

    Parameters
    ----------
    configs : dict
        Entradas do tests.json, por nome.
    """
    print("Executando TODOS os testes definidos em tests.json...")
    failures: list[str] = []
    for name, config in configs.items():
        if config.get("skip"):
            reason = config.get("skip_reason", "no reason given")
            print(f"\n{'=' * 20} PULANDO TESTE: {name.upper()} {'=' * 20}")
            print(f"[SKIP] {reason}")
            continue
        print(f"\n{'=' * 20} INICIANDO TESTE: {name.upper()} {'=' * 20}")
        try:
            _run_config(config)
            print(
                f"{'-' * 20} TESTE {name.upper()} FINALIZADO COM SUCESSO "
                f"{'-' * 20}"
            )
        except (RuntimeError, OSError, subprocess.SubprocessError) as e:
            failures.append(name)
            print(f"[ERRO] O teste '{name}' falhou: {e}")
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
    _run_config(config)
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
