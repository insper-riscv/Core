-- ============================================================================
-- Conferência da PMP sobre a busca de instrução (Smpmp)
-- ============================================================================
-- Combinacional. Confere a palavra do PC com um pmp_check e, com ISA_ZCA, a
-- palavra seguinte com um segundo: uma instrução de 32 bits em endereço
-- múltiplo de 2 e não de 4 ocupa as duas, e as duas precisam ser executáveis.
-- O bit 1 de o_denied só sobe quando a instrução usa a segunda palavra.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.pmp_consts.all;

entity pmp_fetch is
    port (
        -- PC da instrução.
        i_pc     : in    word_st;
        -- Endereço da instrução seguinte: PC + 4, ou PC + 2 numa instrução de 16 bits.
        i_pc4    : in    word_st;
        -- Campos pmpcfg de todas as entradas.
        i_cfg    : in    pmp_cfg_array_t;
        -- pmpaddr de todas as entradas.
        i_paddr  : in    pmp_word_array_t;
        -- Máscaras NAPOT de todas as entradas.
        i_napot  : in    pmp_word_array_t;
        -- A busca é feita no modo M.
        i_priv_m : in    std_logic;
        -- MML e MMWP de mseccfg (Smepmp).
        i_secfg  : in    pmp_secfg_st := (others => '0');
        -- A PMP nega a palavra do PC (bit 0) ou a seguinte (bit 1).
        o_denied : out   std_logic_vector(1 downto 0)
    );
end entity pmp_fetch;

architecture rtl of pmp_fetch is

    -- A palavra do PC é executável.
    signal lo_allowed : std_logic;
    -- A palavra seguinte é executável.
    signal hi_allowed : std_logic;
    -- A instrução ocupa duas palavras.
    signal split      : std_logic;

begin

    inst_lo : entity work.pmp_check
        port map (
            i_addr    => i_pc,
            i_cfg     => i_cfg,
            i_paddr   => i_paddr,
            i_napot   => i_napot,
            i_priv_m  => i_priv_m,
            i_read    => '0',
            i_write   => '0',
            i_exec    => '1',
            i_secfg   => i_secfg,
            o_allowed => lo_allowed
        );

    -- pc + 4 cai na palavra seguinte à do PC.
    gen_hi : if ISA_ZCA generate

        inst_hi : entity work.pmp_check
            port map (
                i_addr    => i_pc4,
                i_cfg     => i_cfg,
                i_paddr   => i_paddr,
                i_napot   => i_napot,
                i_priv_m  => i_priv_m,
                i_read    => '0',
                i_write   => '0',
                i_exec    => '1',
                i_secfg   => i_secfg,
                o_allowed => hi_allowed
            );

    end generate gen_hi;

    gen_no_hi : if not ISA_ZCA generate
        hi_allowed <= '1';
    end generate gen_no_hi;

    split <= '1' when (ISA_ZCA and i_pc(1) = '1' and i_pc4(1) = '1') else '0';

    o_denied(0) <= not lo_allowed;
    o_denied(1) <= split and (not hi_allowed);

end architecture rtl;
