-- ============================================================================
-- Banco de CSRs das interrupções não mascaráveis retomáveis (Smrnmi)
-- ============================================================================
-- mnscratch (0x740), mnepc (0x741), mncause (0x742) e mnstatus (0x744).
--
--   - mnstatus tem NMIE no bit 3 e MNPP nos bits 12:11. NMIE sai do reset em
--     '0'; o programa só consegue ligá-lo, e a tomada de uma NMI o desliga.
--     MNRET o liga de novo. Sem o modo U, MNPP lê "11".
--   - A tomada de uma NMI grava em mnepc o PC da instrução abortada, em
--     mncause só o bit de interrupção e em MNPP o modo corrente.
--   - mnepc tem o bit 0 em zero; o bit 1 é gravável só com ISA_ZCA, como o do mepc.
--
-- Sem ISA_SMRNMI nenhum endereço é deste banco e NMIE vale sempre '1'.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.csr_addr_consts.all;

entity csr_rnmi_bank is
    port (
        -- Sinal de clock do sistema.
        i_clk        : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst        : in    std_logic;
        -- Endereço de 12 bits do CSR.
        i_addr       : in    std_logic_vector(11 downto 0);
        -- Valor a gravar, já calculado pela operação CSR.
        i_wdata      : in    word_st;
        -- Efetiva a escrita de uma instrução CSR neste ciclo.
        i_we         : in    std_logic;
        -- Pulso de tomada de interrupção não mascarável.
        i_nmi_take   : in    std_logic;
        -- PC da instrução abortada pela NMI.
        i_pc         : in    word_st;
        -- Pulso de MNRET.
        i_mnret_take : in    std_logic;
        -- O modo corrente é M.
        i_priv_m     : in    std_logic;
        -- O endereço é deste banco.
        o_known      : out   std_logic;
        -- Valor lido, zero fora dos endereços deste banco.
        o_rdata      : out   word_st;
        -- mnstatus.NMIE.
        o_nmie       : out   std_logic;
        -- O MNPP de mnstatus é M.
        o_mnpp_m     : out   std_logic;
        -- Endereço de retorno de MNRET.
        o_mnepc      : out   word_st
    );
end entity csr_rnmi_bank;

architecture rtl of csr_rnmi_bank is

    -- Valor de mncause de uma NMI: só o bit de interrupção, sem código de causa.
    constant CAUSE_NMI       : word_st := std_logic_vector(shift_left(to_unsigned(1, XLEN), XLEN - 1));
    -- Posição do bit NMIE de mnstatus.
    constant MNSTATUS_NMIE   : natural := 3;
    -- Posição do bit baixo do campo MNPP de mnstatus.
    constant MNSTATUS_MNPP_LO : natural := 11;

    -- NMIE registrado.
    signal nmie_q     : std_logic := '0';
    -- MNPP registrado ('1' é M).
    signal mnpp_q     : std_logic := '1';
    -- mnscratch registrado.
    signal scratch_q  : word_st   := (others => '0');
    -- Bit 1 gravado em mnepc por uma NMI e por uma escrita de CSR.
    signal pc_bit1    : std_logic;
    -- O mesmo bit vindo da escrita.
    signal wdata_bit1 : std_logic;
    -- mnepc registrado.
    signal mnepc_q    : word_st   := (others => '0');
    -- mncause registrado.
    signal mncause_q  : word_st   := (others => '0');
    -- Palavra de mnstatus como o programa a lê.
    signal status_word : word_st;
    -- O endereço é o de mnscratch.
    signal sel_scratch : std_logic;
    -- O endereço é o de mnepc.
    signal sel_epc     : std_logic;
    -- O endereço é o de mncause.
    signal sel_cause   : std_logic;
    -- O endereço é o de mnstatus.
    signal sel_status  : std_logic;

begin

    gen_rnmi : if ISA_SMRNMI generate

        sel_scratch <= to_sl(i_addr = ADDR_MNSCRATCH);
        sel_epc     <= to_sl(i_addr = ADDR_MNEPC);
        sel_cause   <= to_sl(i_addr = ADDR_MNCAUSE);
        sel_status  <= to_sl(i_addr = ADDR_MNSTATUS);

        pc_bit1    <= i_pc(1) when ISA_ZCA else '0';
        wdata_bit1 <= i_wdata(1) when ISA_ZCA else '0';

        proc_rnmi : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                if i_rst = '1' then
                    nmie_q    <= '0';
                    mnpp_q    <= to_sl(not ISA_U);
                    scratch_q <= (others => '0');
                    mnepc_q   <= (others => '0');
                    mncause_q <= (others => '0');
                elsif i_nmi_take = '1' then
                    nmie_q    <= '0';
                    mnpp_q    <= i_priv_m;
                    mnepc_q   <= i_pc((XLEN - 1) downto 2) & pc_bit1 & '0';
                    mncause_q <= CAUSE_NMI;
                elsif i_mnret_take = '1' then
                    nmie_q <= '1';
                elsif i_we = '1' then
                    if sel_scratch = '1' then
                        scratch_q <= i_wdata;
                    end if;
                    if sel_epc = '1' then
                        mnepc_q <= i_wdata((XLEN - 1) downto 2) & wdata_bit1 & '0';
                    end if;
                    if sel_cause = '1' then
                        mncause_q <= i_wdata;
                    end if;
                    if sel_status = '1' then
                        nmie_q <= nmie_q or i_wdata(MNSTATUS_NMIE);
                        mnpp_q <= (i_wdata(MNSTATUS_MNPP_LO) and i_wdata(MNSTATUS_MNPP_LO + 1)) or
                                  to_sl(not ISA_U);
                    end if;
                end if;
            end if;

        end process proc_rnmi;

        status_word <=
        (
            MNSTATUS_MNPP_LO     => mnpp_q,
            MNSTATUS_MNPP_LO + 1 => mnpp_q,
            MNSTATUS_NMIE        => nmie_q,
            others               => '0'
        );

        o_known <= sel_scratch or sel_epc or sel_cause or sel_status;
        o_rdata <= (scratch_q and (word_st'range => sel_scratch)) or
                   (mnepc_q and (word_st'range => sel_epc)) or
                   (mncause_q and (word_st'range => sel_cause)) or
                   (status_word and (word_st'range => sel_status));

        o_nmie   <= nmie_q;
        o_mnpp_m <= mnpp_q;
        o_mnepc  <= mnepc_q;

    end generate gen_rnmi;

    gen_no_rnmi : if not ISA_SMRNMI generate
        sel_scratch <= '0';
        sel_epc     <= '0';
        sel_cause   <= '0';
        sel_status  <= '0';
        nmie_q      <= '1';
        mnpp_q      <= '1';
        scratch_q   <= (others => '0');
        mnepc_q     <= (others => '0');
        mncause_q   <= (others => '0');
        status_word <= (others => '0');
        o_known     <= '0';
        o_rdata     <= (others => '0');
        o_nmie      <= '1';
        o_mnpp_m    <= '1';
        o_mnepc     <= (others => '0');
    end generate gen_no_rnmi;

end architecture rtl;
