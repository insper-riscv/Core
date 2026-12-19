"""Testes de permissão do modo U, da PMP e da Smrnmi contra o Spike.

Monta os programas de tests/priv para cada configuração, roda no Spike
e no núcleo (GHDL e cocotb) e compara as assinaturas. Precisa do
toolchain riscv32-unknown-elf, do Spike e do GHDL (a imagem dev_tools
tem os três).
Uso, na raiz do repositório::

    uv run python tests/priv/run.py [configuração ...]
"""

import shutil
import struct
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

from cocotb_tools.check_results import get_results
from cocotb_tools.runner import get_runner

ROOT = Path(__file__).resolve().parents[2]
PRIV = ROOT / "tests/priv"
BUILD = ROOT / "build/priv"
GCC = "riscv32-unknown-elf-gcc"
OBJCOPY = "riscv32-unknown-elf-objcopy"
BASE_SETS = "ISA_ZICSR=true ISA_ZICNTR=true ISA_U=true PRIV_ACCESS_FAULTS=true"


@dataclass(frozen=True)
class Config:
    """Uma configuração do núcleo e o Spike que a espelha.

    Attributes
    ----------
    name : str
        Nome da configuração.
    pmp : int
        Entradas de PMP (0, 16 ou 64).
    smrnmi : bool
        Tem a Smrnmi.
    source : str
        Programa de tests/priv.
    spike : bool
        A referência é o Spike; sem ele, a seção .expected do programa.
    irq : bool
        Liga as interrupções de máquina.
    fetch : str
        Endereços de busca que o testbench confere depois da NMI.
    compressed : bool
        Liga a Zca no núcleo, no montador e no Spike.
    pairs : bool
        Liga a Zilsd e a Zclsd, com a Zca.
    smepmp : bool
        Liga a Smepmp no núcleo e no Spike.
    triggers : bool
        Liga a Sdtrig, com 8 gatilhos mcontrol6 no núcleo e os mesmos 11
        gatilhos no Spike.
    extensions : tuple of str
        Outras extensões ligadas no núcleo, no montador e no Spike.
    spike_modes : str
        Modos de privilégio do Spike.
    """

    name: str
    pmp: int
    smrnmi: bool
    source: str = "priv.S"
    spike: bool = True
    irq: bool = False
    fetch: str = ""
    compressed: bool = False
    pairs: bool = False
    smepmp: bool = False
    triggers: bool = False
    extensions: tuple[str, ...] = ()
    spike_modes: str = "mu"

    @property
    def march(self) -> str:
        """Base e letras da ISA que o montador e o Spike recebem.

        Returns
        -------
        str
            ``rv32i`` ou ``rv32ic``.
        """
        return f"rv32i{'c' if self.compressed else ''}"

    @property
    def pair_extensions(self) -> str:
        """Sufixo das extensões de par de registradores.

        Returns
        -------
        str
            ``_zilsd_zclsd`` ou nada.
        """
        return "_zilsd_zclsd" if self.pairs else ""

    @property
    def extension_suffix(self) -> str:
        """Sufixo das demais extensões.

        Returns
        -------
        str
            Um ``_nome`` por extensão.
        """
        return "".join(f"_{name}" for name in self.extensions)


CONFIGS = (
    Config("pmp16_smrnmi", 16, True),
    Config("pmp64", 64, False),
    Config("pmp16", 16, False),
    Config("umode", 0, False),
    Config("split", 16, False, "split.S", compressed=True),
    Config("sdtrig", 0, False, "sdtrig.S", triggers=True),
    Config("sdtrig_c", 0, False, "sdtrig_c.S", compressed=True, triggers=True),
    Config("nmi", 16, True, "nmi.S", spike=False, irq=True),
    Config("boot", 0, True, "bootsim.S", spike=False, fetch="0x4 0xC"),
    Config("pairs", 16, False, "pairs.S", compressed=True, pairs=True),
    Config("smepmp", 64, False, "smepmp.S", smepmp=True),
    Config("zcmp", 16, False, "zcmp.S", compressed=True, extensions=("zcmp",)),
    Config("zcmt", 16, False, "zcmt.S", compressed=True, extensions=("zcmt",)),
    Config(
        "sscofpmf",
        0,
        False,
        "sscofpmf.S",
        irq=True,
        extensions=("zihpm", "sscofpmf"),
        # o Spike só aceita a Sscofpmf num hart com modo S
        spike_modes="msu",
    ),
)


def run(command: list[str]) -> None:
    """Executa um comando e falha com a saída dele.

    Parameters
    ----------
    command : list of str
        Comando e argumentos.

    Raises
    ------
    RuntimeError
        Quando o comando sai com erro.
    """
    done = subprocess.run(  # noqa: S603
        command, capture_output=True, text=True, check=False, cwd=ROOT
    )
    if done.returncode != 0:
        raise RuntimeError(f"{command}\n{done.stdout}{done.stderr}")


def build_reference(config: Config, out: Path) -> None:
    """Monta o programa e gera a assinatura de referência.

    Parameters
    ----------
    config : Config
        Configuração.
    out : Path
        Pasta de saída.
    """
    elf = out / "priv.elf"
    macros = [f"-DPMP={config.pmp}"]
    if config.smrnmi:
        macros.append("-DSMRNMI")
    run(
        [
            GCC,
            f"-march={config.march}_zicsr_zifencei{config.pair_extensions}"
            f"{config.extension_suffix}",
            "-mabi=ilp32",
            "-nostdlib",
            "-nostartfiles",
            "-T",
            str(PRIV / "link.ld"),
            "-Wl,--no-relax",
            *macros,
            f"-I{ROOT / 'src'}",
            str(PRIV / config.source),
            "-o",
            str(elf),
        ]
    )
    run([OBJCOPY, "-O", "binary", "-j", ".text", str(elf), f"{elf}.bin"])
    if not config.spike:
        expected = out / "expected.bin"
        run(
            [
                OBJCOPY,
                "-O",
                "binary",
                "-j",
                ".expected",
                str(elf),
                str(expected),
            ]
        )
        data = expected.read_bytes()
        (out / "reference.sig").write_text(
            "".join(f"{w:08x}\n" for (w,) in struct.iter_unpack("<I", data)),
            "utf-8",
        )
        return
    isa = f"{config.march}_zicsr_zicntr_zicclsm{config.pair_extensions}"
    isa += config.extension_suffix
    if config.smrnmi:
        isa += "_smrnmi"
    if config.smepmp:
        isa += "_smepmp"
    triggers = ["--triggers=11"] if config.triggers else []
    spike = shutil.which("spike")
    if spike is None:
        raise RuntimeError("spike not found")
    run(
        [
            spike,
            f"--isa={isa}",
            f"--priv={config.spike_modes}",
            "--disable-dtb",
            "--wfi-as-nop",
            "--log-commits",
            f"--log={out / 'commits.log'}",
            f"--pmpregions={config.pmp}",
            *triggers,
            "-m0x0:0x20000",
            f"+signature={out / 'reference.sig'}",
            "+signature-granularity=4",
            str(elf),
        ]
    )


def core_sets(config: Config) -> str:
    """Constantes do config_pkg da configuração.

    Parameters
    ----------
    config : Config
        Configuração.

    Returns
    -------
    str
        Lista ``CONSTANTE=valor`` separada por espaço.
    """
    switches = (
        (config.smrnmi, "ISA_SMRNMI=true"),
        (config.pairs, "ISA_ZILSD=true ISA_ZCLSD=true"),
        (config.smepmp, "ISA_SMEPMP=true"),
        (config.compressed, "ISA_ZCA=true"),
        (config.triggers, "ISA_SDTRIG=true DBG_TRIGGERS=8"),
        (config.irq or bool(config.fetch), "PRIV_M_INTERRUPTS=true"),
    )
    extra = [constant for wanted, constant in switches if wanted]
    extra += [f"ISA_{name.upper()}=true" for name in config.extensions]
    return " ".join([BASE_SETS, f"PRIV_PMP_ENTRIES={config.pmp}", *extra])


def run_core(config: Config, out: Path) -> bool:
    """Roda o programa no núcleo e diz se a assinatura bate.

    Parameters
    ----------
    config : Config
        Configuração.
    out : Path
        Pasta de saída.

    Returns
    -------
    bool
        Verdadeiro se a assinatura é igual à do Spike.
    """
    package = out / "config_pkg.vhd"
    sets = core_sets(config)
    run(["bash", "formal/config_variant.sh", "--set", sets, str(package)])
    listed = (ROOT / "profiles/rv32im_zicsr.yaml").read_text("utf-8")
    sources: list[Path] = []
    for line in listed.splitlines():
        if line.startswith("  - src/"):
            path = ROOT / line.removeprefix("  - ")
            sources.append(package if path.name == "config_pkg.vhd" else path)
    runner = get_runner("ghdl")
    runner.build(
        sources=sources,
        hdl_toplevel="core",
        build_dir=out / "sim",
        build_args=["--std=08"],
        parameters={"rvfi_trace": True} if config.spike else {},
        always=True,
    )
    results = runner.test(
        hdl_toplevel="core",
        test_module="tests.priv.core_run",
        build_dir=out / "sim",
        test_args=["--std=08"],
        parameters={"rvfi_trace": True} if config.spike else {},
        extra_env={
            "PRIV_IMAGE": str(out / "priv.elf.bin"),
            "PRIV_SIGNATURE": str(out / "reference.sig"),
            "PRIV_OUTPUT": str(out / "core.sig"),
            "PRIV_FETCH": config.fetch,
            "PRIV_COMMITS": (str(out / "commits.log") if config.spike else ""),
        },
    )
    return get_results(results)[1] == 0


def main() -> int:
    """Roda as configurações pedidas, ou todas.

    Returns
    -------
    int
        Zero se todas passaram.
    """
    # o cocotb importa tests.priv.core_run da raiz do repositório
    sys.path.insert(0, str(ROOT))
    wanted = sys.argv[1:]
    failed: list[str] = []
    for config in CONFIGS:
        if wanted and config.name not in wanted:
            continue
        out = BUILD / config.name
        out.mkdir(parents=True, exist_ok=True)
        build_reference(config, out)
        ok = run_core(config, out)
        words = (out / "reference.sig").read_text("utf-8").split()
        used = next((i + 1 for i, w in enumerate(words) if w == "0000c0de"), 0)
        print(f"priv {config.name}: {'PASS' if ok else 'FAIL'} ({used} words)")
        if not ok:
            failed.append(config.name)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
