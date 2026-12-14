"""Testes de stage_wb: seleção da palavra lida, extensão e write-back.

O estágio escolhe a palavra bruta pela região (memória de instruções,
SDRAM ou memória de dados), junta as duas palavras de um load que
cruzou, estende o dado e escolhe entre o resultado da ULA e o dado lido.
"""

import cocotb
from cocotb.triggers import Timer

from tests.python.unittests.checks import Prng, check_equal
from tests.python.unittests.dut import Dut

MASK32 = 0xFFFFFFFF
LW, LH, LHU, LB, LBU = range(5)


def sign(value: int, bits: int) -> int:
    """Estende o sinal de um valor de bits de largura.

    Parameters
    ----------
    value : int
        Valor a estender.
    bits : int
        Largura do valor, em bits.

    Returns
    -------
    int
        Valor estendido para 32 bits.
    """
    return value | (MASK32 << bits) & MASK32 if value >> (bits - 1) else value


def extend(op: int, data: int, offset: int) -> int:
    """Modelo do extensor de loads (extender_dmem).

    Parameters
    ----------
    op : int
        Operação do load (LW, LH, LHU, LB ou LBU).
    data : int
        Palavra lida.
    offset : int
        Deslocamento do endereço dentro da palavra.

    Returns
    -------
    int
        Dado carregado e estendido.
    """
    half = (data >> (8 * min(offset, 2))) & 0xFFFF
    byte = (data >> (8 * offset)) & 0xFF
    return {
        LW: data,
        LH: sign(half, 16),
        LHU: half,
        LB: sign(byte, 8),
        LBU: byte,
    }.get(op, 0)


def expected_data(fields: dict[str, int]) -> int:
    """Modelo do dado final de write-back.

    Parameters
    ----------
    fields : dict[str, int]
        Entradas do estágio.

    Returns
    -------
    int
        Dado esperado no write-back.
    """
    if fields["is_imem"]:
        raw = fields["imem_data2"]
    elif fields["is_sdram"]:
        raw = fields["ext_rdata"]
    else:
        raw = fields["dmem_rdata"]
    offset = fields["alu_out"] & 3
    if fields["is_cross"]:
        pair = (raw << 32) | fields["first_word"]
        raw, offset = (pair >> (8 * offset)) & MASK32, 0
    loaded = extend(fields["ext_dmem_op"], raw, offset)
    return loaded if fields["wb_sel"] else fields["alu_out"]


def random_fields(prng: Prng) -> dict[str, int]:
    """Sorteia um vetor de entradas do estágio.

    Parameters
    ----------
    prng : Prng
        Gerador pseudoaleatório reprodutível.

    Returns
    -------
    dict[str, int]
        Valor de cada entrada.
    """
    fields = {
        name: prng.getrandbits(32)
        for name in (
            "alu_out",
            "imem_data2",
            "dmem_rdata",
            "first_word",
            "ext_rdata",
        )
    }
    fields["rd_idx"] = prng.getrandbits(5)
    fields["ext_dmem_op"] = prng.randint(0, 7)
    for name in ("valid", "we_reg", "wb_sel", "is_imem", "is_sdram"):
        fields[name] = prng.getrandbits(1)
    fields["is_cross"] = prng.getrandbits(1)
    if fields["is_cross"] and fields["alu_out"] & 3 == 0:
        # O MEM/WB só marca cruzamento com deslocamento de 1 a 3 bytes.
        fields["alu_out"] |= prng.randint(1, 3)
    return fields


def decoded(fields: dict[str, int]) -> dict[str, int]:
    """Devolve as entradas que o MEM/WB decodifica do endereço.

    Parameters
    ----------
    fields : dict[str, int]
        Entradas do estágio.

    Returns
    -------
    dict[str, int]
        Entradas ext_off e cross_sel.
    """
    offset = fields["alu_out"] & 3
    cross = fields["is_cross"]
    return {
        "ext_off": 0 if cross else offset,
        "cross_sel": (1 << (offset - 1)) if cross else 0,
    }


@cocotb.test()
async def test_write_back(dut: Dut) -> None:
    """Região, junção, extensão e seleção batem com o modelo."""
    prng = Prng(0xBACC)
    for index in range(600):
        fields = random_fields(prng)
        for name, value in (fields | decoded(fields)).items():
            getattr(dut, f"i_{name}").value = value
        await Timer(1, unit="ns")
        label = (index, fields["ext_dmem_op"])
        check_equal(int(dut.o_wb_data.value), expected_data(fields), label)
        check_equal(
            int(dut.o_wb_we.value), fields["we_reg"] & fields["valid"], label
        )
        check_equal(int(dut.o_wb_rd.value), fields["rd_idx"], label)
