-- ============================================================================
-- Envoltório de prova da permissão de busca
-- ============================================================================
-- Liga o pmp_fetch ao fetch_access, como o núcleo faz entre ID e EX, e monta a
-- referência de cada palavra da instrução: um pmp_check e um fetch_access
-- sobre o endereço da palavra, que nunca cruza. As propriedades formais
-- comparam os dois lados.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.pmp_consts.all;

entity fetch_guard_wrap is
    port (
        -- PC da instrução.
        i_pc         : in    word_st;
        -- Endereço da instrução seguinte.
        i_pc4        : in    word_st;
        -- Endereço da primeira palavra da instrução.
        i_word0      : in    word_st;
        -- Endereço da palavra seguinte.
        i_word1      : in    word_st;
        -- Endereço da palavra depois da seguinte, o pc + 4 da referência de i_word1.
        i_word2      : in    word_st;
        -- Campos pmpcfg de todas as entradas.
        i_cfg        : in    pmp_cfg_array_t;
        -- pmpaddr de todas as entradas.
        i_paddr      : in    pmp_word_array_t;
        -- Máscaras NAPOT de todas as entradas.
        i_napot      : in    pmp_word_array_t;
        -- A busca é feita no modo M.
        i_priv_m     : in    std_logic;
        -- A busca é permitida.
        o_ok         : out   std_logic;
        -- Endereço da parte que falhou.
        o_fault_addr : out   word_st;
        -- A PMP permite cada palavra.
        o_ref_pmp    : out   std_logic_vector(1 downto 0);
        -- O mapa permite cada palavra.
        o_ref_exec   : out   std_logic_vector(1 downto 0)
    );
end entity fetch_guard_wrap;

architecture rtl of fetch_guard_wrap is

    -- Negação entregue pelo estágio ID.
    signal denied : std_logic_vector(1 downto 0);

begin

    inst_pmp_fetch : entity work.pmp_fetch
        port map (
            i_pc     => i_pc,
            i_pc4    => i_pc4,
            i_cfg    => i_cfg,
            i_paddr  => i_paddr,
            i_napot  => i_napot,
            i_priv_m => i_priv_m,
            o_denied => denied
        );

    inst_fetch_access : entity work.fetch_access
        port map (
            i_pc         => i_pc,
            i_pc4        => i_pc4,
            i_denied     => denied,
            o_ok         => o_ok,
            o_fault_addr => o_fault_addr
        );

    inst_ref_pmp0 : entity work.pmp_check
        port map (
            i_addr    => i_word0,
            i_cfg     => i_cfg,
            i_paddr   => i_paddr,
            i_napot   => i_napot,
            i_priv_m  => i_priv_m,
            i_read    => '0',
            i_write   => '0',
            i_exec    => '1',
            o_allowed => o_ref_pmp(0)
        );

    inst_ref_pmp1 : entity work.pmp_check
        port map (
            i_addr    => i_word1,
            i_cfg     => i_cfg,
            i_paddr   => i_paddr,
            i_napot   => i_napot,
            i_priv_m  => i_priv_m,
            i_read    => '0',
            i_write   => '0',
            i_exec    => '1',
            o_allowed => o_ref_pmp(1)
        );

    inst_ref_exec0 : entity work.fetch_access
        port map (
            i_pc         => i_word0,
            i_pc4        => i_word1,
            i_denied     => "00",
            o_ok         => o_ref_exec(0),
            o_fault_addr => open
        );

    inst_ref_exec1 : entity work.fetch_access
        port map (
            i_pc         => i_word1,
            i_pc4        => i_word2,
            i_denied     => "00",
            o_ok         => o_ref_exec(1),
            o_fault_addr => open
        );

end architecture rtl;
