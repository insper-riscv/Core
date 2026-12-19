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
    SRC / "M/muldiv_consts.vhd",
    SRC / "shared/alu_consts.vhd",
    SRC / "shared/ext_imm_consts.vhd",
    SRC / "shared/ext_dmem_consts.vhd",
    SRC / "shared/wb_sel_consts.vhd",
    SRC / "Zimop/zimop_consts.vhd",
    SRC / "Zihintntl/zihintntl_consts.vhd",
    SRC / "Zihintpause/zihintpause_consts.vhd",
    SRC / "common/src/flip_flop.vhd",
    SRC / "common/src/generic_register.vhd",
    SRC / "shared/mem_map_consts.vhd",
    SRC / "shared/word_consts.vhd",
    SRC / "Zicond/zicond_consts.vhd",
    SRC / "Zba/zba_consts.vhd",
    SRC / "Zbb/zbb_consts.vhd",
    SRC / "Zbs/zbs_consts.vhd",
    SRC / "Zbkb/zbkb_consts.vhd",
    SRC / "Zbc/zbc_consts.vhd",
    SRC / "Zbkx/zbkx_consts.vhd",
    SRC / "Zicsr/trap_consts.vhd",
    SRC / "Zca/zca_consts.vhd",
    SRC / "Zilsd/zilsd_consts.vhd",
    SRC / "Zca/zca_encode.vhd",
    SRC / "Zcmt/zcmt_consts.vhd",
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
    SRC / "Smpmp/pmp_consts.vhd",
    SRC / "U/csr_umode_bank.vhd",
    SRC / "Smepmp/csr_mseccfg_bank.vhd",
    SRC / "Smpmp/csr_pmp_bank.vhd",
    SRC / "Smepmp/pmp_mml.vhd",
    SRC / "Smpmp/pmp_check.vhd",
    SRC / "Smrnmi/csr_rnmi_bank.vhd",
    SRC / "Zicsr/csr_mmode_bank.vhd",
    SRC / "Zcmt/csr_jvt_bank.vhd",
    SRC / "Sdext/sdext_pkg.vhd",
    SRC / "Sdext/csr_debug_bank.vhd",
    SRC / "Sdtrig/sdtrig_pkg.vhd",
    SRC / "Sdtrig/csr_trigger_bank.vhd",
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
    SRC / "Zba/zba_decode.vhd",
    SRC / "Zbb/zbb_decode.vhd",
    SRC / "Zbs/zbs_decode.vhd",
    SRC / "Zbkb/zbkb_decode.vhd",
    SRC / "Zbc/zbc_decode.vhd",
    SRC / "Zbkx/zbkx_decode.vhd",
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
    "-gisa_zba=true",
    "-gisa_zbb=true",
    "-gisa_zbs=true",
    "-gisa_zbc=true",
    "-gisa_zbkb=true",
    "-gisa_zbkc=true",
    "-gisa_zbkx=true",
)
# O caminho da manipulação de bits, depois dos decodificadores: o
# decode_hub, o extensor de imediato e as unidades.
BITMANIP_SOURCES = (
    *HUB_SOURCES,
    SRC / "core/decode_hub.vhd",
    SRC / "I-E/extender_imm.vhd",
    SRC / "common/src/adder.vhd",
    SRC / "Zba/zba_unit.vhd",
    SRC / "Zbb/zbb_unit.vhd",
    SRC / "Zbs/zbs_unit.vhd",
    SRC / "Zbkb/zbkb_unit.vhd",
    SRC / "Zbc/zbc_unit.vhd",
    SRC / "Zbkx/zbkx_unit.vhd",
    SRC / "core/bitmanip_units.vhd",
)
STAGE_EX = SRC / "core/stage_ex.vhd"
IRQ_PROBES = (
    "pr_en=dut.inst_mmode_bank.irq_en_reg",
    "pr_mie=dut.inst_mmode_bank.mstatus_mie",
    "pr_mpie=dut.inst_mmode_bank.mstatus_mpie",
    "pr_mode=dut.inst_mmode_bank.mtvec_mode",
    "pr_mtvec=dut.inst_mmode_bank.mtvec_reg",
)
# Sonda do RLB do banco do mseccfg, dentro do csr_pmp_bank.
SMEPMP_PROBES = ("pr_rlb=dut.gen_pmp_inst_mseccfg_bank.rlb_q",)
# Sonda do vetor que diz qual banco de CSRs reconhece o endereço.
BANK_PROBES = ("pr_claims=dut.bank_claims",)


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
