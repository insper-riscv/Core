"""Testes de loads e stores que cruzam o limite de palavra.

Os acessos rodam na memória de dados e na SDRAM, qualquer que seja a
latência do escravo.

LW e LH, LHU, SW e SH em cada deslocamento da primeira e da segunda
palavra de um buffer rodam no núcleo, e o resultado é comparado com um
modelo em nível de byte: os loads contra o valor que o modelo lê, os
stores contra as três palavras do buffer depois do acesso. O núcleo não
tem Zicsr, então um trap apareceria em o_trap e o teste falharia.
"""

from collections.abc import Callable, Sequence

import cocotb

from tests.python.unittests.checks import Prng, check_true
from tests.python.unittests.cores.harness import (
    DATA_BASE,
    DONE_ADDR,
    run_program,
)
from tests.python.unittests.cores.illegal_instruction import NOP
from tests.python.unittests.cores.misaligned_half import (
    lh,
    lhu,
    load_constant,
    lw,
    sh,
)
from tests.python.unittests.cores.sdram_stall import (
    SDRAM_BASE,
    addi,
    jal_self,
    lui,
    sw,
)
from tests.python.unittests.dut import Dut

MIN_TRAP_CYCLE = 4

BUFFER_OFFSET = 0x400
SLOT_BASE = 0x100
WORDS = [0x44F6A577, 0x00112233, 0x8899AABB]
STORED = 0xA1B2C3D4
OFFSETS = (0, 1, 2, 3)
BASES = (0, 4)


def _bytes(words: Sequence[int]) -> list[int]:
    return [(w >> (8 * i)) & 0xFF for w in words for i in range(4)]


def _read(memory: Sequence[int], address: int, size: int, signed: bool) -> int:
    end = address + size
    value = int.from_bytes(bytes(memory[address:end]), "little")
    if signed and value >> (8 * size - 1):
        value -= 1 << (8 * size)
    return value & 0xFFFFFFFF


class _Builder:
    """Monta o programa e o resultado esperado em cada slot.

    Inicia o programa, com o buffer na região dada.

    Parameters
    ----------
    region : str
        Região do buffer, ``"dmem"`` ou ``"sdram"``.
    """

    base_reg = 8

    def __init__(self, region: str) -> None:
        self.program = [NOP, lui(7, DATA_BASE >> 12)]
        if region == "dmem":
            self.program += [addi(self.base_reg, 7, BUFFER_OFFSET)]
        else:
            self.program += [lui(self.base_reg, SDRAM_BASE >> 12)]
        self.program += load_constant(13, STORED)
        self.expected: dict[int, int] = {}
        self.slots = 0

    def result_slot(self, value: int) -> int:
        """Reserva o próximo slot de resultado e devolve o deslocamento.

        Parameters
        ----------
        value : int
            Valor esperado no slot.

        Returns
        -------
        int
            Deslocamento do slot a partir de DATA_BASE.
        """
        address = DATA_BASE + SLOT_BASE + 4 * self.slots
        self.expected[address] = value
        self.slots += 1
        return SLOT_BASE + 4 * (self.slots - 1)

    def reset_buffer(self) -> None:
        """Grava as palavras iniciais do buffer."""
        for i, word in enumerate(WORDS):
            self.program += [
                *load_constant(12, word),
                sw(12, self.base_reg, 4 * i),
            ]

    def loads(self) -> None:
        """Lê cada endereço desalinhado com LW, LH e LHU."""
        memory = _bytes(WORDS)
        for encode, size, signed in (
            (lw, 4, True),
            (lh, 2, True),
            (lhu, 2, False),
        ):
            for base in BASES:
                for offset in OFFSETS:
                    address = base + offset
                    value = _read(memory, address, size, signed)
                    self.program += [
                        encode(20, self.base_reg, address),
                        sw(20, 7, self.result_slot(value)),
                    ]

    def stores(self) -> None:
        """Grava em cada endereço desalinhado com SW e SH."""
        for encode, size in ((sw, 4), (sh, 2)):
            for base in BASES:
                for offset in OFFSETS:
                    address = base + offset
                    memory = _bytes(WORDS)
                    end = address + size
                    memory[address:end] = list(
                        STORED.to_bytes(4, "little")[:size]
                    )
                    self.reset_buffer()
                    self.program.append(encode(13, self.base_reg, address))
                    for word in range(3):
                        first = 4 * word
                        last = first + 4
                        chunk = bytes(memory[first:last])
                        value = int.from_bytes(chunk, "little")
                        self.program += [
                            lw(20, self.base_reg, 4 * word),
                            sw(20, 7, self.result_slot(value)),
                        ]


def _build(region: str) -> tuple[list[int], dict[int, int]]:
    """Devolve o programa e o resultado esperado de cada slot.

    Parameters
    ----------
    region : str
        Região do buffer, ``"dmem"`` ou ``"sdram"``.

    Returns
    -------
    tuple[list[int], dict[int, int]]
        Palavras do programa e valor esperado por endereço.
    """
    builder = _Builder(region)
    builder.reset_buffer()
    builder.loads()
    builder.stores()
    builder.program += [
        addi(14, 0, 1),
        sw(14, 7, DONE_ADDR - DATA_BASE),
        jal_self(),
    ]
    return builder.program, builder.expected


async def _run(
    dut: Dut,
    region: str,
    stall_for: Callable[[int], int] | None = None,
) -> None:
    program, expected = _build(region)
    trapped: list[int] = []
    cycles = [0]

    def watch(d: Dut) -> None:
        """Conta ciclos e registra um trap depois dos primeiros."""
        cycles[0] += 1
        # A primeira busca responde com uma palavra vazia antes de a
        # memória de programa ser lida.
        if cycles[0] > MIN_TRAP_CYCLE and int(d.o_trap.value):
            trapped.append(cycles[0])

    dmem = await run_program(
        dut,
        program,
        max_cycles=60000,
        sdram={} if region == "sdram" else None,
        sdram_stall=stall_for,
        monitor=watch,
    )
    check_true(not trapped, "the core signalled a trap")
    wrong = {
        hex(a): (hex(dmem.get(a, -1)), hex(v))
        for a, v in expected.items()
        if dmem.get(a) != v
    }
    check_true(not wrong, f"slot: (got, expected) {wrong}")


@cocotb.test()
async def test_data_memory(dut: Dut) -> None:
    """Todos os casos na memória de dados interna."""
    await _run(dut, "dmem")


@cocotb.test()
async def test_sdram_without_stall(dut: Dut) -> None:
    """Todos os casos na SDRAM, com o escravo pronto no mesmo ciclo."""
    await _run(dut, "sdram", lambda _n: 0)


@cocotb.test()
async def test_sdram_with_stalls(dut: Dut) -> None:
    """Verifica a SDRAM com stalls.

    Todos os casos na SDRAM com um a cinco ciclos de stall por acesso.
    """
    generator = Prng(7)
    await _run(dut, "sdram", lambda _n: generator.randint(1, 5))
