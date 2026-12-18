-- =============================================================================
-- Permissão de busca da instrução em EX
--
-- Junta as duas condições da falha de acesso de instrução (causa 1): a região
-- executável do mapa (PRIV_ACCESS_FAULTS) e a negação da PMP, que chega
-- conferida do estágio ID. Uma instrução de 32 bits em endereço múltiplo de 2 e
-- não de 4 (ISA_ZCA) ocupa a palavra do PC e a seguinte: a busca vale só se as
-- duas passam. O endereço da falha (mtval) é o da primeira parte que falhou: o
-- PC, ou o da segunda palavra quando a primeira passa. Combinacional.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.mem_map_consts.all;

entity fetch_access is
    port (
        -- PC da instrução.
        i_pc         : in    word_st;
        -- Endereço da instrução seguinte: PC + 4, ou PC + 2 numa instrução de 16 bits.
        i_pc4        : in    word_st;
        -- A PMP nega a palavra do PC (bit 0) ou a seguinte (bit 1).
        i_denied     : in    std_logic_vector(1 downto 0);
        -- A busca é permitida.
        o_ok         : out   std_logic;
        -- Endereço da parte da busca que falhou (vale com o_ok em '0').
        o_fault_addr : out   word_st
    );
end entity fetch_access;

architecture rtl of fetch_access is

    -- A instrução ocupa duas palavras.
    signal split  : std_logic;
    -- Endereço da segunda palavra.
    signal hi     : word_st;
    -- A palavra do PC passa.
    signal lo_ok  : std_logic;
    -- A segunda palavra passa, ou a instrução não a usa.
    signal hi_ok  : std_logic;

begin

    -- Os bits 1 de pc e de pc + 4 são iguais só numa instrução de 32 bits; em pc + 2 eles diferem.
    split <= '1' when (ISA_ZCA and i_pc(1) = '1' and i_pc4(1) = '1') else '0';
    hi    <= i_pc4((XLEN - 1) downto 2) & "00";

    lo_ok <= '1' when ((not PRIV_ACCESS_FAULTS) or addr_executable(unsigned(i_pc))) and i_denied(0) = '0' else
             '0';
    hi_ok <= '1' when split = '0' or
                      (((not PRIV_ACCESS_FAULTS) or addr_executable(unsigned(hi))) and i_denied(1) = '0') else
             '0';

    o_ok         <= lo_ok and hi_ok;
    o_fault_addr <= hi when (split = '1' and lo_ok = '1') else i_pc;

end architecture rtl;
