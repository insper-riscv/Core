"""Sessão de trace num teste: configura, recolhe e decodifica.

A ``TraceSession`` escreve os registradores do codificador no começo do
programa, como o ``riscv-tools trace``, recolhe o fluxo dele, desliga o
trace depois que o programa grava ``DONE_ADDR`` e decodifica o que saiu
com o ``riscv-tools trace decode``. O código para o decodificador
vem das palavras que o RVFI retirou.
"""

import json
import subprocess
import tempfile
from collections.abc import Callable
from pathlib import Path
from typing import Any, TypedDict, Unpack

from tests.python.unittests.checks import check_true
from tests.python.unittests.cores.harness import DONE_ADDR
from tests.python.utils.rhti import watch
from tests.python.utils.rvfi import Record, TraceRecorder

# Endereços de palavra dos registradores do codificador.
TE_CONTROL, TE_FEATURES = 0, 2
TE_DATA_CONTROL = 4
# trTeActive, trTeEnable, trTeInstTracing e trTeEmpty.
ACTIVE, ENABLE, TRACING, EMPTY = 1, 2, 4, 8
# trTeInstMode 3 (BTM) e 6 (HTM e E-Trace) e a parada do hart.
BRANCH_MODE = 3 << 4
HISTORY_MODE = 6 << 4
STALL_ENABLE = 1 << 13
# Sincronização por pacotes a cada 2^(4 + 0) deles.
SYNC_16 = 1 << 16
# Ciclos entre a escrita do dado final e o fim do trace.
STOP_DELAY = 40
# Ciclos que o programa segue rodando para o codificador esvaziar.
DRAIN = 600
# Instruções do começo que podem ficar fora do trace.
SKIPPED = 12
NOP = 0x00000013
# Os dois bits baixos de uma instrução de 32 bits.
WIDE = 3
# Sem Zca o endereço informado não leva os dois bits baixos.
NO_ZCA = {"address-lsb": "2"}


def elf_image(code: dict[int, tuple[int, int]]) -> bytes:
    """Monta um ELF de 32 bits com as instruções executadas.

    Parameters
    ----------
    code : dict[int, tuple[int, int]]
        Palavra e tamanho em bytes de cada endereço.

    Returns
    -------
    bytes
        O arquivo, com um segmento executável de 0 ao último endereço.
    """
    end = max(address + size for address, (_, size) in code.items())
    text = bytearray(end + 2)
    for address, (word, size) in code.items():
        text[slice(address, address + size)] = word.to_bytes(4, "little")[
            :size
        ]
    header = b"\x7fELF\x01\x01\x01" + bytes(9)
    header += b"".join(
        value.to_bytes(width, "little")
        for value, width in (
            (2, 2),
            (243, 2),
            (1, 4),
            (0, 4),
            (52, 4),
            (0, 4),
            (0, 4),
            (52, 2),
            (32, 2),
            (1, 2),
            (0, 2),
            (0, 2),
            (0, 2),
        )
    )
    segment = b"".join(
        value.to_bytes(4, "little")
        for value in (1, 84, 0, 0, len(text), len(text), 5, 4)
    )
    return header + segment + bytes(text)


def decode(
    elf: bytes,
    stream: bytes,
    options: dict[str, str],
    platform: str = "",
) -> list[dict[str, Any]]:
    """Decodifica um trace com o ``riscv-tools``.

    Parameters
    ----------
    elf : bytes
        O programa.
    stream : bytes
        Os bytes que o codificador entregou.
    options : dict[str, str]
        O ``--option`` do decodificador.
    platform : str, optional
        ``platform.yaml`` da N-Trace; vazio decodifica E-Trace.

    Returns
    -------
    list[dict[str, Any]]
        Um registro por evento.
    """
    with tempfile.TemporaryDirectory() as folder:
        program = Path(folder) / "program.elf"
        recorded = Path(folder) / "trace.bin"
        program.write_bytes(elf)
        recorded.write_bytes(stream)
        # O teste compara endereços: um addr2line que não responde nada
        # dispensa o do RISC-V, que a imagem de VHDL não tem.
        locator = Path(folder) / "riscv32-unknown-elf-addr2line"
        locator.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        locator.chmod(0o700)
        command = [
            "riscv-tools",
            "trace",
            "decode",
            "--protocol",
            "NTRACE" if platform else "ETRACE",
            "--format",
            "json",
            "--addr2line",
            str(locator),
            "--elf",
            str(program),
            "--input",
            str(recorded),
        ]
        for name, value in options.items():
            command += ["--option", f"{name}={value}"]
        if platform:
            settings = Path(folder) / "platform.yaml"
            settings.write_text(platform, encoding="utf-8")
            command += ["--platform", str(settings)]
        done = subprocess.run(
            command, capture_output=True, text=True, check=False
        )
    check_true(done.returncode == 0, f"trace decode: {done.stderr}")
    return [json.loads(line) for line in done.stdout.splitlines()]


class SessionOptions(TypedDict, total=False):
    """Opções por nome de ``TraceSession``."""

    control: int
    ready: Callable[[int], bool]
    data: int
    mode: int
    writes: tuple[tuple[int, int], ...]
    instructions: bool


class TraceSession:
    """Configura o codificador e recolhe o trace de um programa.

    Parameters
    ----------
    dut : Any
        O ``trace_core_wrap``.
    features : int
        ``trTeInstFeatures``.
    **options
        ``control`` (bits a mais de ``trTeControl``), ``ready`` (se o
        destino aceita no ciclo), ``data`` (``trTeDataControl``),
        ``mode`` (``trTeInstMode``, já na posição dele) e ``writes``
        (pares de registrador e valor escritos antes de ligar o trace) e
        ``instructions`` (falso deixa o trace de instruções desligado).
    """

    def __init__(
        self,
        dut: Any,
        features: int = 0,
        **options: Unpack[SessionOptions],
    ) -> None:
        self.dut = dut
        self.stream = bytearray()
        self.stalls = 0
        self._ready = options.get("ready")
        self._cycle = 0
        mode = options.get("mode", HISTORY_MODE)
        base = ACTIVE | mode | options.get("control", SYNC_16)
        tracing = TRACING if options.get("instructions", True) else 0
        self._writes = [
            (TE_CONTROL, ACTIVE),
            (TE_FEATURES, features),
            (TE_DATA_CONTROL, options.get("data", 0)),
            *options.get("writes", ()),
            (TE_CONTROL, base),
            (TE_CONTROL, base | ENABLE),
            (TE_CONTROL, base | ENABLE | tracing),
        ]
        self._stop = base
        self._stop_in = -1
        self.recorder = TraceRecorder(dut)
        dut.i_te_write.value = 0
        dut.i_te_address.value = TE_CONTROL
        dut.i_te_ready.value = 1
        self.task = watch(dut, self._sample)

    def _sample(self) -> None:
        """Um ciclo: escritas, fluxo e fim do programa."""
        dut = self.dut
        self._cycle += 1
        self._done()
        write = self._writes.pop(0) if self._writes else None
        dut.i_te_write.value = int(write is not None)
        address = TE_CONTROL if write is None else write[0]
        dut.i_te_address.value = address
        if write is not None:
            dut.i_te_data_in.value = write[1]
        ready = True if self._ready is None else self._ready(self._cycle)
        dut.i_te_ready.value = int(ready)
        self.stalls += str(dut.o_te_stall.value) == "1"
        if ready and str(dut.o_te_valid.value) == "1":
            count = int(dut.o_te_bytes.value) + 1
            word = int(dut.o_te_data.value)
            self.stream += word.to_bytes(4, "little")[:count]

    def _done(self) -> None:
        """Desliga o trace um pouco depois do fim do programa."""
        dut = self.dut
        if (
            self._stop_in < 0
            and str(dut.o_dmem_wren.value) == "1"
            and int(dut.o_dmem_addr.value) == DONE_ADDR
        ):
            self._stop_in = STOP_DELAY
        elif self._stop_in > 0:
            self._stop_in -= 1
            if self._stop_in == 0:
                self._writes.append((TE_CONTROL, self._stop))

    def finish(self) -> list[Record]:
        """Encerra a sessão, com o codificador vazio.

        Returns
        -------
        list[Record]
            Os registros RVFI do programa.
        """
        control = int(self.dut.o_te_data_out.value)
        check_true(bool(control & EMPTY), "o codificador não esvaziou")
        self.task.cancel()
        return self.recorder.stop()

    def check_path(
        self,
        records: list[Record],
        options: dict[str, str],
        platform: str = "",
    ) -> list[dict[str, Any]]:
        """Confere o caminho decodificado contra o executado.

        Parameters
        ----------
        records : list[Record]
            Os registros RVFI.
        options : dict[str, str]
            O ``--option`` do decodificador.

        Returns
        -------
        list[dict[str, Any]]
            Os eventos decodificados.
        """
        code = {
            r["pc_rdata"]: (r["insn"], 4 if r["insn"] & WIDE == WIDE else 2)
            for r in records
        }
        events = decode(elf_image(code), bytes(self.stream), options, platform)
        decoded = [e["pc"] for e in events if "insn" in e]
        executed = [r["pc_rdata"] for r in records if r["valid"]]
        check_true(bool(decoded), "nada foi decodificado")
        start = _align(executed, decoded)
        end = start + len(decoded)
        check_true(
            len(executed) - end <= STOP_DELAY + DRAIN,
            f"o trace para cedo: {end} de {len(executed)}",
        )
        return events


def _common(left: list[int], right: list[int]) -> int:
    """Conta os endereços iguais desde o começo."""
    for index, (a, b) in enumerate(zip(left, right, strict=False)):
        if a != b:
            return index
    return min(len(left), len(right))


def _align(executed: list[int], decoded: list[int]) -> int:
    """Acha onde o trace começa; o caminho tem de ser igual dali."""
    matches = [
        _common(executed[start:][: len(decoded)], decoded)
        for start in range(SKIPPED)
    ]
    best = max(matches)
    start = matches.index(best)
    low = max(best - 4, 0)
    around = [hex(pc) for pc in decoded[low:][:8]]
    wanted = [hex(pc) for pc in executed[start:][low:][:8]]
    check_true(
        best == len(decoded),
        f"caminho difere após {best} de {len(decoded)}: "
        f"decodificado {around}, executado {wanted}",
    )
    return start
