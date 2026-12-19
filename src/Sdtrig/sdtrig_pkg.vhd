-- =============================================================================
-- Constantes e tipos dos gatilhos de depuração (extensão Sdtrig)
--
-- Endereços dos CSRs, campos de tdata1 e os registros que ligam o banco dos
-- gatilhos (csr_trigger_bank) à unidade que os compara em EX (trigger_unit),
-- conforme o capítulo "Sdtrig" da RISC-V Debug Specification 1.0.
--
-- Há DBG_TRIGGERS gatilhos mcontrol6 (instrução, load e store), nos índices de
-- tselect a partir de zero, seguidos de um gatilho icount, um itrigger e um
-- etrigger.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;

package sdtrig_pkg is

    -- Endereço do CSR tselect.
    constant ADDR_TSELECT  : std_logic_vector(11 downto 0) := x"7A0";
    -- Endereço do CSR tdata1.
    constant ADDR_TDATA1   : std_logic_vector(11 downto 0) := x"7A1";
    -- Endereço do CSR tdata2.
    constant ADDR_TDATA2   : std_logic_vector(11 downto 0) := x"7A2";
    -- Endereço do CSR tdata3, que lê zero.
    constant ADDR_TDATA3   : std_logic_vector(11 downto 0) := x"7A3";
    -- Endereço do CSR tinfo.
    constant ADDR_TINFO    : std_logic_vector(11 downto 0) := x"7A4";
    -- Endereço do CSR tcontrol.
    constant ADDR_TCONTROL : std_logic_vector(11 downto 0) := x"7A5";

    -- Maior número de gatilhos mcontrol6.
    constant TRIG_MAX : natural := 8;

    -- Tipos de tdata1: icount, itrigger, etrigger, mcontrol6 e gatilho desligado.
    constant TYPE_ICOUNT    : std_logic_vector(3 downto 0) := x"3";
    -- Tipo itrigger.
    constant TYPE_ITRIGGER  : std_logic_vector(3 downto 0) := x"4";
    -- Tipo etrigger.
    constant TYPE_ETRIGGER  : std_logic_vector(3 downto 0) := x"5";
    -- Tipo mcontrol6.
    constant TYPE_MCONTROL6 : std_logic_vector(3 downto 0) := x"6";
    -- Tipo de um gatilho desligado.
    constant TYPE_DISABLED  : std_logic_vector(3 downto 0) := x"F";

    -- Comparações de mcontrol6.match que o núcleo faz.
    constant MATCH_EQUAL : std_logic_vector(1 downto 0) := "00";
    -- Faixa em potência de 2 codificada em tdata2.
    constant MATCH_NAPOT : std_logic_vector(1 downto 0) := "01";
    -- Maior ou igual a tdata2.
    constant MATCH_GE    : std_logic_vector(1 downto 0) := "10";
    -- Menor que tdata2.
    constant MATCH_LT    : std_logic_vector(1 downto 0) := "11";

    -- Configuração de um gatilho mcontrol6, como o comparador a usa.
    type trig_cfg_t is record
        -- Dispara na execução da instrução.
        execute : std_logic;
        -- Dispara num load.
        load    : std_logic;
        -- Dispara num store.
        store   : std_logic;
        -- Vale no modo M.
        m       : std_logic;
        -- Vale no modo U.
        u       : std_logic;
        -- A ação é entrar no modo de depuração, e não a exceção de breakpoint.
        debug   : std_logic;
        -- Só dispara junto do gatilho seguinte.
        chain   : std_logic;
        -- Comparação (MATCH_EQUAL, MATCH_NAPOT, MATCH_GE ou MATCH_LT).
        match   : std_logic_vector(1 downto 0);
        -- Valor comparado (tdata2).
        value   : word_st;
        -- Máscara da comparação NAPOT, calculada na escrita.
        mask    : word_st;
    end record trig_cfg_t;

    -- Configuração de todos os gatilhos mcontrol6.
    type trig_cfg_array_t is array (0 to TRIG_MAX - 1) of trig_cfg_t;

    -- Gatilho desligado.
    constant TRIG_CFG_OFF : trig_cfg_t :=
    (
        execute => '0',
        load    => '0',
        store   => '0',
        m       => '0',
        u       => '0',
        debug   => '0',
        chain   => '0',
        match   => MATCH_EQUAL,
        value   => (others => '0'),
        mask    => (others => '0')
    );

end package sdtrig_pkg;
