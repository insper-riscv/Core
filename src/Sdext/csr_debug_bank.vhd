-- ============================================================================
-- Banco de CSRs do modo de depuração (extensão Sdext)
-- ============================================================================
-- dcsr (0x7B0), dpc (0x7B1), dscratch0 (0x7B2), dscratch1 (0x7B3) e o espelho
-- de data0 do Debug Module (0x7B4). Os endereços só são reconhecidos no modo
-- de depuração, então fora dele o acesso é uma instrução ilegal.
--
--   - dcsr: debugver = 4; ebreakm (bit 15), ebreaku (bit 12, só com ISA_U),
--     step (bit 2) e prv (bits 1:0) são graváveis; cause (bits 8:6) e nmip
--     (bit 3) são somente leitura; mprven (bit 4) vale '1'. stepie, stopcount
--     e stoptime valem '0': o passo a passo mascara as interrupções e os
--     contadores e o time seguem no modo de depuração. prv é WARL: sem ISA_U
--     vale sempre "11", e com ele qualquer valor diferente de "11" vira U.
--   - A entrada no modo de depuração grava dpc, cause e prv. dpc tem o bit 0
--     em zero, e o bit 1 é gravável só com ISA_ZCA, como o do mepc.
--   - 0x7B4 lê i_data e a escrita pulsa o_data_we com o valor em o_data.
--
-- Sem ISA_SDEXT nenhum endereço é deste banco.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.sdext_pkg.all;

entity csr_debug_bank is
    port (
        -- Sinal de clock do sistema.
        i_clk     : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst     : in    std_logic;
        -- Endereço de 12 bits do CSR.
        i_addr    : in    std_logic_vector(11 downto 0);
        -- Valor a gravar, já calculado pela operação CSR.
        i_wdata   : in    word_st;
        -- Efetiva a escrita de uma instrução CSR neste ciclo.
        i_we      : in    std_logic;
        -- O hart está no modo de depuração.
        i_mode    : in    std_logic;
        -- Pulso de entrada no modo de depuração.
        i_enter   : in    std_logic;
        -- Causa da entrada.
        i_cause   : in    std_logic_vector(DBG_CAUSE_BITS - 1 downto 0);
        -- Endereço da próxima instrução a executar, gravado em dpc na entrada.
        i_pc      : in    word_st;
        -- O modo corrente é M.
        i_priv_m  : in    std_logic;
        -- Há interrupção não mascarável pendente.
        i_nmip    : in    std_logic;
        -- Valor de data0 do Debug Module.
        i_data    : in    word_st;
        -- O endereço é deste banco.
        o_known   : out   std_logic;
        -- Valor lido, zero fora dos endereços deste banco.
        o_rdata   : out   word_st;
        -- Endereço de retomada.
        o_dpc     : out   word_st;
        -- dcsr.step.
        o_step    : out   std_logic;
        -- dcsr.ebreakm.
        o_ebreakm : out   std_logic;
        -- dcsr.ebreaku.
        o_ebreaku : out   std_logic;
        -- dcsr.prv é M.
        o_prv_m   : out   std_logic;
        -- Pulso de escrita do CSR 0x7B4.
        o_data_we : out   std_logic;
        -- Valor escrito no CSR 0x7B4.
        o_data    : out   word_st
    );
end entity csr_debug_bank;

architecture rtl of csr_debug_bank is

    -- Valor do campo debugver de dcsr (especificação de depuração 1.0).
    constant DCSR_DEBUGVER  : std_logic_vector(3 downto 0) := "0100";
    -- Posição do bit ebreakm de dcsr.
    constant DCSR_EBREAKM   : natural := 15;
    -- Posição do bit ebreaku de dcsr.
    constant DCSR_EBREAKU   : natural := 12;
    -- Posição do bit baixo do campo cause de dcsr.
    constant DCSR_CAUSE_LO  : natural := 6;
    -- Posição do bit mprven de dcsr.
    constant DCSR_MPRVEN    : natural := 4;
    -- Posição do bit nmip de dcsr.
    constant DCSR_NMIP      : natural := 3;
    -- Posição do bit step de dcsr.
    constant DCSR_STEP      : natural := 2;

    -- dcsr.ebreakm registrado.
    signal ebreakm_q  : std_logic := '0';
    -- dcsr.ebreaku registrado.
    signal ebreaku_q  : std_logic := '0';
    -- dcsr.step registrado.
    signal step_q     : std_logic := '0';
    -- dcsr.cause registrado.
    signal cause_q    : std_logic_vector(DBG_CAUSE_BITS - 1 downto 0) := DBG_CAUSE_NONE;
    -- dcsr.prv registrado ('1' é M).
    signal prv_m_q    : std_logic := '1';
    -- dpc registrado.
    signal dpc_q      : word_st   := (others => '0');
    -- dscratch0 registrado.
    signal scratch0_q : word_st   := (others => '0');
    -- dscratch1 registrado.
    signal scratch1_q : word_st   := (others => '0');
    -- Bit 1 gravado em dpc pela entrada.
    signal pc_bit1    : std_logic;
    -- O mesmo bit vindo da escrita.
    signal wdata_bit1 : std_logic;
    -- Palavra de dcsr como o depurador a lê.
    signal dcsr_word  : word_st;
    -- O endereço é o de dcsr.
    signal sel_dcsr     : std_logic;
    -- O endereço é o de dpc.
    signal sel_dpc      : std_logic;
    -- O endereço é o de dscratch0.
    signal sel_scratch0 : std_logic;
    -- O endereço é o de dscratch1.
    signal sel_scratch1 : std_logic;
    -- O endereço é o do espelho de data0.
    signal sel_data     : std_logic;

begin

    gen_sdext : if ISA_SDEXT generate

        sel_dcsr     <= to_sl(i_addr = ADDR_DCSR) and i_mode;
        sel_dpc      <= to_sl(i_addr = ADDR_DPC) and i_mode;
        sel_scratch0 <= to_sl(i_addr = ADDR_DSCRATCH0) and i_mode;
        sel_scratch1 <= to_sl(i_addr = ADDR_DSCRATCH1) and i_mode;
        sel_data     <= to_sl(i_addr = ADDR_DDATA0) and i_mode;

        pc_bit1    <= i_pc(1) when ISA_ZCA else '0';
        wdata_bit1 <= i_wdata(1) when ISA_ZCA else '0';

        proc_debug : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                if i_rst = '1' then
                    ebreakm_q  <= '0';
                    ebreaku_q  <= '0';
                    step_q     <= '0';
                    cause_q    <= DBG_CAUSE_NONE;
                    prv_m_q    <= '1';
                    dpc_q      <= (others => '0');
                    scratch0_q <= (others => '0');
                    scratch1_q <= (others => '0');
                elsif i_enter = '1' then
                    cause_q <= i_cause;
                    prv_m_q <= i_priv_m or to_sl(not ISA_U);
                    dpc_q   <= i_pc((XLEN - 1) downto 2) & pc_bit1 & '0';
                elsif i_we = '1' then
                    if sel_dcsr = '1' then
                        ebreakm_q <= i_wdata(DCSR_EBREAKM);
                        ebreaku_q <= i_wdata(DCSR_EBREAKU) and to_sl(ISA_U);
                        step_q    <= i_wdata(DCSR_STEP);
                        prv_m_q   <= (i_wdata(0) and i_wdata(1)) or to_sl(not ISA_U);
                    end if;
                    if sel_dpc = '1' then
                        dpc_q <= i_wdata((XLEN - 1) downto 2) & wdata_bit1 & '0';
                    end if;
                    if sel_scratch0 = '1' then
                        scratch0_q <= i_wdata;
                    end if;
                    if sel_scratch1 = '1' then
                        scratch1_q <= i_wdata;
                    end if;
                end if;
            end if;

        end process proc_debug;

        proc_dcsr_word : process (all) is

            -- Palavra montada campo a campo.
            variable word : word_st;

        begin

            word                                                    := (others => '0');
            word(31 downto 28)                                      := DCSR_DEBUGVER;
            word(DCSR_EBREAKM)                                      := ebreakm_q;
            word(DCSR_EBREAKU)                                      := ebreaku_q;
            word(DCSR_CAUSE_LO + DBG_CAUSE_BITS - 1 downto DCSR_CAUSE_LO) := cause_q;
            word(DCSR_MPRVEN)                                       := '1';
            word(DCSR_NMIP)                                         := i_nmip;
            word(DCSR_STEP)                                         := step_q;
            word(1 downto 0)                                        := prv_m_q & prv_m_q;
            dcsr_word                                               <= word;

        end process proc_dcsr_word;

        o_known <= sel_dcsr or sel_dpc or sel_scratch0 or sel_scratch1 or sel_data;
        o_rdata <= (dcsr_word and (word_st'range => sel_dcsr)) or
                   (dpc_q and (word_st'range => sel_dpc)) or
                   (scratch0_q and (word_st'range => sel_scratch0)) or
                   (scratch1_q and (word_st'range => sel_scratch1)) or
                   (i_data and (word_st'range => sel_data));

        o_dpc     <= dpc_q;
        o_step    <= step_q;
        o_ebreakm <= ebreakm_q;
        o_ebreaku <= ebreaku_q;
        o_prv_m   <= prv_m_q;
        o_data_we <= i_we and sel_data;
        o_data    <= i_wdata;

    end generate gen_sdext;

    gen_no_sdext : if not ISA_SDEXT generate
        sel_dcsr     <= '0';
        sel_dpc      <= '0';
        sel_scratch0 <= '0';
        sel_scratch1 <= '0';
        sel_data     <= '0';
        pc_bit1      <= '0';
        wdata_bit1   <= '0';
        ebreakm_q    <= '0';
        ebreaku_q    <= '0';
        step_q       <= '0';
        cause_q      <= DBG_CAUSE_NONE;
        prv_m_q      <= '1';
        dpc_q        <= (others => '0');
        scratch0_q   <= (others => '0');
        scratch1_q   <= (others => '0');
        dcsr_word    <= (others => '0');
        o_known      <= '0';
        o_rdata      <= (others => '0');
        o_dpc        <= (others => '0');
        o_step       <= '0';
        o_ebreakm    <= '0';
        o_ebreaku    <= '0';
        o_prv_m      <= '1';
        o_data_we    <= '0';
        o_data       <= (others => '0');
    end generate gen_no_sdext;

end architecture rtl;
