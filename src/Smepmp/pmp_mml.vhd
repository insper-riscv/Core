-- ============================================================================
-- Permissão de uma entrada de PMP com mseccfg.MML (Smepmp)
-- ============================================================================
-- Combinacional. Aplica a tabela do manual ao campo pmpcfg da entrada que casa:
-- RW = 01 é região compartilhada, LRWX = 1111 é compartilhada só de leitura e,
-- nas demais, L = 1 é regra só do modo M e L = 0 só do modo U.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.pmp_consts.all;

entity pmp_mml is
    port (
        -- Campo pmpcfg da entrada.
        i_cfg     : in    pmp_cfg_st;
        -- O acesso é feito no modo M.
        i_priv_m  : in    std_logic;
        -- O acesso é um load.
        i_read    : in    std_logic;
        -- O acesso é um store.
        i_write   : in    std_logic;
        -- O acesso é uma busca de instrução.
        i_exec    : in    std_logic;
        -- A entrada permite o acesso.
        o_allowed : out   std_logic
    );
end entity pmp_mml;

architecture rtl of pmp_mml is

    -- Bit L.
    alias l : std_logic is i_cfg(PMP_BIT_L);
    -- Bit R.
    alias r : std_logic is i_cfg(PMP_BIT_R);
    -- Bit W.
    alias w : std_logic is i_cfg(PMP_BIT_W);
    -- Bit X.
    alias x : std_logic is i_cfg(PMP_BIT_X);
    -- A região é compartilhada (RW = 01).
    signal is_shared : std_logic;
    -- A região é compartilhada só de leitura (LRWX = 1111).
    signal is_shared_ro : std_logic;
    -- A entrada é uma regra do modo do acesso: L = 1 para M e L = 0 para U.
    signal own_mode  : std_logic;
    -- Permissão numa região compartilhada de dados (L = 0).
    signal data_ok   : std_logic;
    -- Permissão numa região compartilhada de código (L = 1).
    signal code_ok   : std_logic;
    -- Permissão numa regra de um só modo.
    signal rule_ok   : std_logic;

begin

    is_shared <= w and (not r);
    is_shared_ro <= l and r and w and x;
    own_mode  <= l xnor i_priv_m;
    data_ok   <= (i_read or i_write) and (i_priv_m or x or i_read);
    code_ok   <= i_exec or (i_read and i_priv_m and x);
    rule_ok   <= own_mode and ((i_read and r) or (i_write and w) or (i_exec and x));

    o_allowed <= code_ok when is_shared = '1' and l = '1' else
                 data_ok when is_shared = '1' else
                 i_read when is_shared_ro = '1' else
                 rule_ok;

end architecture rtl;
