-- ============================================================================
-- Tipos e constantes da proteção de memória física (Smpmp)
-- ============================================================================
-- Formato de pmpcfg (R, W, X, A e L) e os vetores com o estado de todas as
-- entradas, que o banco de CSRs entrega aos verificadores de acesso. Sem
-- entradas (PRIV_PMP_ENTRIES = 0) os vetores têm uma posição, sempre zero.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;

package pmp_consts is

    -- Posição do bit R de um campo pmpcfg.
    constant PMP_BIT_R : natural := 0;
    -- Posição do bit W de um campo pmpcfg.
    constant PMP_BIT_W : natural := 1;
    -- Posição do bit X de um campo pmpcfg.
    constant PMP_BIT_X : natural := 2;
    -- Posição do bit baixo do campo A de um campo pmpcfg.
    constant PMP_BIT_A_LO : natural := 3;
    -- Posição do bit L de um campo pmpcfg.
    constant PMP_BIT_L : natural := 7;

    -- Posição de MML em mseccfg (Smepmp).
    constant PMP_SEC_MML  : natural := 0;
    -- Posição de MMWP em mseccfg.
    constant PMP_SEC_MMWP : natural := 1;
    -- Posição de RLB em mseccfg.
    constant PMP_SEC_RLB  : natural := 2;

    -- Os bits de mseccfg que mudam a conferência de um acesso: MML e MMWP.
    subtype pmp_secfg_st is std_logic_vector(PMP_SEC_MMWP downto PMP_SEC_MML);

    -- Codificação do campo A.
    subtype pmp_mode_st is std_logic_vector(1 downto 0);

    -- Entrada desligada.
    constant PMP_A_OFF   : pmp_mode_st := "00";
    -- Topo de uma faixa (TOR).
    constant PMP_A_TOR   : pmp_mode_st := "01";
    -- Região de 4 bytes alinhada (NA4).
    constant PMP_A_NA4   : pmp_mode_st := "10";
    -- Potência de dois alinhada (NAPOT).
    constant PMP_A_NAPOT : pmp_mode_st := "11";

    -- Posições dos vetores de entradas.
    constant PMP_SLOTS : positive := pick(PRIV_PMP_ENTRIES = 0, 1, PRIV_PMP_ENTRIES);

    -- Campo pmpcfg de uma entrada.
    subtype pmp_cfg_st is std_logic_vector(7 downto 0);

    -- Campos pmpcfg de todas as entradas.
    type pmp_cfg_array_t is array (PMP_SLOTS - 1 downto 0) of pmp_cfg_st;

    -- Palavras de endereço (pmpaddr e máscaras NAPOT) de todas as entradas.
    type pmp_word_array_t is array (PMP_SLOTS - 1 downto 0) of word_st;

end package pmp_consts;
