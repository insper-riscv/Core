"""Testes do trace no modo usuário com instruções comprimidas.

Roda o programa de ``rhti_user`` com o codificador e compara o caminho
decodificado com o RVFI. O protocolo sai do ``TRACE_FORMAT`` do
ambiente.
"""

import os

import cocotb

from tests.python.unittests.checks import check_equal, check_true
from tests.python.unittests.cores.harness import run_program
from tests.python.unittests.cores.ntrace import PLAIN
from tests.python.unittests.cores.rhti_user import (
    HANDLER,
    MACHINE,
    USER,
    USER_CODE,
    program,
)
from tests.python.unittests.dut import Dut
from tests.python.utils.trace_session import DRAIN, TraceSession

NTRACE = os.environ.get("TRACE_FORMAT") == "NTRACE"
# Funct das quatro combinações de modos: nenhum e o salto em sequência.
SEQUENTIAL_JUMP = 4


@cocotb.test()
async def test_user_mode_path(dut: Dut) -> None:
    """Verifica o caminho em U, com e sem o salto em sequência."""
    for features in (0, SEQUENTIAL_JUMP):
        trace = TraceSession(dut, features)
        await run_program(
            dut, program(), max_cycles=20000, boot_fetch=True, drain=DRAIN
        )
        records = trace.finish()
        options: dict[str, str] = {}
        platform = ""
        if NTRACE:
            platform = PLAIN
            if features:
                options = {"sequential-jump": "true"}
        events = trace.check_path(records, options, platform)
        pcs = [e["pc"] for e in events if "insn" in e]
        check_true({USER_CODE, HANDLER} <= set(pcs), "U e M no caminho")
        users = [r for r in records if r["mode"] == USER and r["valid"]]
        check_true(bool(users), "nenhuma instrução em U")
        if not NTRACE:
            privileges = [
                e["privilege"] for e in events if e.get("event") == "context"
            ]
            check_equal(privileges, [MACHINE, USER, MACHINE], "privilégios")
