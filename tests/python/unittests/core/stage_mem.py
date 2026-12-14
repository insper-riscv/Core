"""Testes de stage_mem: roteamento do acesso aos três subsistemas.

O endereço decide a região (memória de instruções, memória de dados
interna ou SDRAM); só ela recebe as habilitações. O acesso desalinhado
que o hardware não executa gera a exceção de endereço e nenhuma memória
é acessada.
"""

import itertools

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import check_equal
from tests.python.unittests.dut import Dut

IMEM, DMEM, SDRAM = 0x1000, 0x9000, 0x40000000
FUNCT3_LW = 0b010
OUTPUTS = (
    "imem_rden2",
    "dmem_en",
    "dmem_wren",
    "dmem_rden",
    "ext_rden",
    "ext_wren",
    "ext_wait",
    "trap_take",
)


async def run(
    dut: Dut, address: int, fields: dict[str, int]
) -> dict[str, int]:
    """Aplica um acesso e devolve as saídas de habilitação.

    Parameters
    ----------
    dut
        Entidade sob teste.
    address : int
        Endereço do acesso.
    fields : dict[str, int]
        Entradas que substituem os valores padrão do acesso.

    Returns
    -------
    dict[str, int]
        O valor de cada saída de ``OUTPUTS``.
    """
    values = {
        "valid": 1,
        "alu_out": address,
        "ea": address,
        "funct3": FUNCT3_LW,
        "store_data": 0xCAFEBABE,
        "byte_mask": 0b1111,
        "we_dmem": 0,
        "re_dmem": 0,
        "en_dmem": 1,
        "ext_ready": 1,
    } | fields
    for name, value in values.items():
        getattr(dut, f"i_{name}").value = value
    await Timer(1, unit="ns")
    return {name: int(getattr(dut, f"o_{name}").value) for name in OUTPUTS}


def expected(region: int, fields: dict[str, int]) -> dict[str, int]:
    """Modela as habilitações de um acesso alinhado e válido.

    Parameters
    ----------
    region : int
        Endereço base da região acessada.
    fields : dict[str, int]
        Entradas do acesso.

    Returns
    -------
    dict[str, int]
        O valor esperado de cada saída de ``OUTPUTS``.
    """
    valid = fields["valid"]
    reads, writes = fields["re_dmem"] & valid, fields["we_dmem"] & valid
    enabled = fields["en_dmem"] & valid
    access = enabled if region == SDRAM else 0
    internal = region == DMEM
    return {
        "imem_rden2": int(region == IMEM) & reads,
        "dmem_en": int(internal) & enabled,
        "dmem_wren": int(internal) & writes,
        "dmem_rden": int(internal) & reads,
        "ext_rden": access & fields["re_dmem"],
        "ext_wren": access & fields["we_dmem"],
        "ext_wait": access & (1 - fields["ext_ready"]),
        "trap_take": 0,
    }


@cocotb.test()
async def test_region_routing(dut: Dut) -> None:
    """Cada região recebe só as suas habilitações."""
    for region, valid, kind, enable, ready in itertools.product(
        (IMEM, DMEM, SDRAM), (0, 1), ((0, 0), (1, 0), (0, 1)), (0, 1), (0, 1)
    ):
        fields = {
            "valid": valid,
            "re_dmem": kind[0],
            "we_dmem": kind[1],
            "en_dmem": enable,
            "ext_ready": ready,
        }
        seen = await run(dut, region, fields)
        check_equal(seen, expected(region, fields), fields)


@cocotb.test()
async def test_data_passes_through(dut: Dut) -> None:
    """Endereço, dado e máscara chegam inalterados às memórias."""
    await run(dut, DMEM, {"re_dmem": 1})
    check_equal(
        int(dut.o_dmem_addr.value), DMEM, "endereço da memória de dados"
    )
    check_equal(
        int(dut.o_dmem_wdata.value), 0xCAFEBABE, "dado da memória de dados"
    )
    check_equal(
        int(dut.o_dmem_byteena.value), 0b1111, "máscara da memória de dados"
    )
    await run(dut, SDRAM, {"we_dmem": 1, "byte_mask": 0b0110})
    check_equal(int(dut.o_ext_addr.value), SDRAM, "endereço da SDRAM")
    check_equal(int(dut.o_ext_wdata.value), 0xCAFEBABE, "dado da SDRAM")
    check_equal(int(dut.o_ext_byteena.value), 0b0110, "máscara da SDRAM")
    await run(dut, IMEM, {"re_dmem": 1})
    check_equal(
        int(dut.o_imem_addr2.value), IMEM, "endereço da memória de instruções"
    )


@cocotb.test()
async def test_misaligned_address_trap(dut: Dut) -> None:
    """O acesso desalinhado fora dos dados gera exceção de endereço."""
    for opcode_fields, cause in (({"re_dmem": 1}, 4), ({"we_dmem": 1}, 6)):
        funct3 = FUNCT3_LW
        fields = opcode_fields | {"ea": IMEM + 1, "funct3": funct3}
        seen = await run(dut, IMEM + 1, fields)
        check_equal(seen["trap_take"], 1, cause)
        check_equal(int(dut.o_trap_cause.value), cause, "mcause")
        check_equal(int(dut.o_trap_tval.value), IMEM + 1, "mtval")
        for name, value in seen.items():
            if name != "trap_take":
                check_equal(value, 0, f"{name} com trap")
    seen = await run(dut, DMEM + 1, {"re_dmem": 1})
    check_equal(seen["trap_take"], 0, "desalinhado em dmem é executado")
    check_equal(seen["dmem_rden"], 1, "o acesso segue")
