"""Tabela de permissões do manual da Smepmp, para os testes.

Com ``mseccfg.MML`` cada valor de L, R, W e X de uma entrada tem as
permissões listadas aqui, escritas a partir do manual e não do VHDL.
"""

R, W, X, L = 1, 2, 4, 0x80
MML, MMWP, RLB = 1, 2, 4

# Permissões do modo M e do modo U de cada LRWX, na ordem do manual.
TABLE: dict[str, tuple[str, str]] = {
    "0000": ("", ""),
    "0001": ("", "x"),
    "0010": ("rw", "r"),
    "0011": ("rw", "rw"),
    "0100": ("", "r"),
    "0101": ("", "rx"),
    "0110": ("", "rw"),
    "0111": ("", "rwx"),
    "1000": ("", ""),
    "1001": ("x", ""),
    "1010": ("x", "x"),
    "1011": ("rx", "x"),
    "1100": ("r", ""),
    "1101": ("rx", ""),
    "1110": ("rw", ""),
    "1111": ("r", "r"),
}

ACCESS = {R: "r", W: "w", X: "x"}


def lrwx(cfg: int) -> str:
    """Devolva L, R, W e X de um campo pmpcfg como texto.

    Parameters
    ----------
    cfg : int
        Campo pmpcfg.

    Returns
    -------
    str
        Quatro dígitos binários.
    """
    return "".join(str(int(bool(cfg & bit))) for bit in (L, R, W, X))


def grant(cfg: int, priv_m: int, access: int, secfg: int) -> int:
    """Diga se a entrada que casou permite o acesso.

    Parameters
    ----------
    cfg : int
        Campo pmpcfg da entrada.
    priv_m : int
        Acesso do modo M.
    access : int
        Bit R, W ou X do tipo de acesso.
    secfg : int
        Bits MML e MMWP de mseccfg.

    Returns
    -------
    int
        1 se o acesso passa.
    """
    if secfg & MML:
        rights = TABLE[lrwx(cfg)][0 if priv_m else 1]
        return int(ACCESS[access] in rights)
    return int(bool((priv_m and not cfg & L) or cfg & access))


def no_match(priv_m: int, access: int, secfg: int) -> int:
    """Diga se um acesso que nenhuma entrada casa passa.

    Parameters
    ----------
    priv_m : int
        Acesso do modo M.
    access : int
        Bit R, W ou X do tipo de acesso.
    secfg : int
        Bits MML e MMWP de mseccfg.

    Returns
    -------
    int
        1 se o acesso passa.
    """
    denied = secfg & MMWP or (secfg & MML and access == X)
    return int(bool(priv_m and not denied))
