-- =============================================================================
-- Constantes e registros do modo de depuração (extensão Sdext)
--
-- Endereços dos CSRs de depuração, causas de entrada no modo de depuração
-- (campo cause de dcsr), codificações que o modo de depuração trata fora do
-- pipeline e os dois registros que ligam o controle do hart (debug_ctrl) ao
-- estágio EX. Os endereços e as causas são os da RISC-V Debug Specification
-- 1.0; 0x7B4 fica na faixa reservada ao modo de depuração (0x7B0 a 0x7BF) e é
-- o espelho do registrador data0 do Debug Module (hartinfo.dataaccess = 0).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;

package sdext_pkg is

    -- Endereço do CSR dcsr (Debug Control and Status).
    constant ADDR_DCSR      : std_logic_vector(11 downto 0) := x"7B0";
    -- Endereço do CSR dpc (Debug PC).
    constant ADDR_DPC       : std_logic_vector(11 downto 0) := x"7B1";
    -- Endereço do CSR dscratch0.
    constant ADDR_DSCRATCH0 : std_logic_vector(11 downto 0) := x"7B2";
    -- Endereço do CSR dscratch1.
    constant ADDR_DSCRATCH1 : std_logic_vector(11 downto 0) := x"7B3";
    -- Endereço do CSR que espelha o registrador data0 do Debug Module.
    constant ADDR_DDATA0    : std_logic_vector(11 downto 0) := x"7B4";

    -- Largura do campo cause de dcsr.
    constant DBG_CAUSE_BITS      : natural := 3;
    -- Sem entrada no modo de depuração desde o reset.
    constant DBG_CAUSE_NONE      : std_logic_vector(DBG_CAUSE_BITS - 1 downto 0) := "000";
    -- Um EBREAK com dcsr.ebreakm ou dcsr.ebreaku.
    constant DBG_CAUSE_EBREAK    : std_logic_vector(DBG_CAUSE_BITS - 1 downto 0) := "001";
    -- Um gatilho (Sdtrig) com a ação de entrar no modo de depuração.
    constant DBG_CAUSE_TRIGGER   : std_logic_vector(DBG_CAUSE_BITS - 1 downto 0) := "010";
    -- Pedido de parada do Debug Module (haltreq).
    constant DBG_CAUSE_HALTREQ   : std_logic_vector(DBG_CAUSE_BITS - 1 downto 0) := "011";
    -- Uma instrução executada com dcsr.step.
    constant DBG_CAUSE_STEP      : std_logic_vector(DBG_CAUSE_BITS - 1 downto 0) := "100";
    -- Parada logo depois do reset (resethaltreq).
    constant DBG_CAUSE_RESETHALT : std_logic_vector(DBG_CAUSE_BITS - 1 downto 0) := "101";

    -- Codificação de EBREAK, que encerra a sequência de instruções no modo de depuração.
    constant DBG_INSTR_EBREAK : std_logic_vector(31 downto 0) := x"00100073";
    -- Codificação de DRET, que sai do modo de depuração.
    constant DBG_INSTR_DRET   : std_logic_vector(31 downto 0) := x"7B200073";

    -- O que o controle de depuração diz ao estágio EX.
    type dbg_ctrl_t is record
        -- O hart está no modo de depuração.
        mode      : std_logic;
        -- Há parada pendente: a instrução em EX é abortada e o hart entra no modo de depuração.
        halt      : std_logic;
        -- Causa (dcsr.cause) da parada pendente.
        cause     : std_logic_vector(DBG_CAUSE_BITS - 1 downto 0);
        -- A parada pendente vale já na primeira instrução que chega a EX (passo a passo ou parada no reset), então
        -- aborta também as instruções que uma interrupção não aborta: FENCE.I e as do Zcmp.
        halt_first : std_logic;
        -- Interrupções mascaradas por um passo a passo em andamento.
        irq_block : std_logic;
        -- Pulso de saída do modo de depuração: o PC volta a dpc.
        resume    : std_logic;
        -- Valor de data0 do Debug Module, lido pelo CSR 0x7B4.
        data      : word_st;
    end record dbg_ctrl_t;

    -- O que o estágio EX diz ao controle de depuração.
    type dbg_stat_t is record
        -- Pulso: o hart entra no modo de depuração neste ciclo.
        enter   : std_logic;
        -- Pulso: a instrução do modo de depuração terminou em exceção.
        exc     : std_logic;
        -- dcsr.step.
        step    : std_logic;
        -- Pulso de escrita do CSR 0x7B4.
        data_we : std_logic;
        -- Valor escrito no CSR 0x7B4.
        data    : word_st;
    end record dbg_stat_t;

    -- Controle com o modo de depuração ausente.
    constant DBG_CTRL_NONE : dbg_ctrl_t :=
    (
        mode       => '0',
        halt       => '0',
        cause      => DBG_CAUSE_NONE,
        halt_first => '0',
        irq_block  => '0',
        resume     => '0',
        data       => (others => '0')
    );
    -- Estado com o modo de depuração ausente.
    constant DBG_STAT_NONE : dbg_stat_t :=
    (
        enter   => '0',
        exc     => '0',
        step    => '0',
        data_we => '0',
        data    => (others => '0')
    );

end package sdext_pkg;
