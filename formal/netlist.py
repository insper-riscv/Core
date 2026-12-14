"""Fontes das netlists e a descrição de uma prova, para o run.py."""

from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"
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
)
CORE_PROFILE = ROOT / "profiles/rv32im_zicsr.yaml"
CORE_FILE = SRC / "core/core.vhd"
# O decodificador mestre e os decodificadores que ele instancia, na
# ordem de análise.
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
# Constantes das extensões que têm decodificador, todas ligadas na prova
# do decode_hub.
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
    "pr_en=dut.irq_en_reg",
    "pr_mie=dut.mstatus_mie",
    "pr_mpie=dut.mstatus_mpie",
    "pr_mode=dut.mtvec_mode",
    "pr_mtvec=dut.mtvec_reg",
)


@dataclass(frozen=True)
class Unit:
    """Uma netlist: o arquivo analisado por último e como sintetizá-lo.

    ``replaces`` nomeia o arquivo da lista de fontes que ``vhdl`` (um
    mutante) substitui; ``bank`` troca o banco de contadores de eventos;
    ``config`` troca o config_pkg; ``extra`` acrescenta fontes antes de
    ``vhdl``.
    """

    vhdl: Path
    entity: str
    name: str
    generics: tuple[str, ...] = ()
    config: Path | None = None
    extra: tuple[Path, ...] = ()
    replaces: Path | None = None
    bank: Path | None = None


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


def unit_files(unit: Unit, config: Path) -> list[Path]:
    """Lista de fontes da unidade, na ordem de análise do GHDL."""
    trade = {DEFAULT_CONFIG: config, BANK: unit.bank or BANK}
    files = [trade.get(source, source) for source in NETLIST_SOURCES]
    if unit.replaces in files:
        files[files.index(unit.replaces)] = unit.vhdl
        return [*files, *unit.extra]
    if unit.replaces in unit.extra:
        extra = [unit.vhdl if f == unit.replaces else f for f in unit.extra]
        return [*files, *extra]
    return [*files, *unit.extra, unit.vhdl]
