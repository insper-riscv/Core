-- ============================================================================
-- Banco do mseccfg (Smepmp)
-- ============================================================================
-- mseccfg (0x747) com MML (bit 0), MMWP (bit 1) e RLB (bit 2), e mseccfgh
-- (0x757), que lê zero. O csr_pmp_bank instancia este banco, porque os três
-- bits mudam o que ele aceita escrever.
--
--   - MML e MMWP, uma vez em 1, só voltam a 0 no reset.
--   - RLB deixa escrever entradas travadas. Com RLB em 0 e alguma entrada com
--     L = 1, mesmo desligada, a escrita em RLB é ignorada até o reset.
--   - Reset: os três bits em zero.
--
-- Sem ISA_SMEPMP os endereços não existem e as saídas ficam em zero.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.csr_addr_consts.all;
use work.pmp_consts.all;

entity csr_mseccfg_bank is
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
        -- Alguma entrada de PMP tem L = 1.
        i_any_locked : in    std_logic;
        -- O endereço é deste banco.
        o_known      : out   std_logic;
        -- Valor lido, zero fora de mseccfg.
        o_rdata      : out   word_st;
        -- MML e MMWP, que os verificadores de acesso leem.
        o_secfg      : out   pmp_secfg_st;
        -- RLB: as travas das entradas não valem para a escrita.
        o_rlb        : out   std_logic
    );
end entity csr_mseccfg_bank;

architecture rtl of csr_mseccfg_bank is

    -- MML e MMWP registrados.
    signal secfg_q : pmp_secfg_st := (others => '0');
    -- RLB registrado.
    signal rlb_q   : std_logic    := '0';
    -- O endereço é o de mseccfg.
    signal sel_low : std_logic;

begin

    gen_smepmp : if ISA_SMEPMP generate

        sel_low <= to_sl(i_addr = ADDR_MSECCFG);
        o_known <= sel_low or to_sl(i_addr = ADDR_MSECCFGH);

        proc_mseccfg : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                if i_rst = '1' then
                    secfg_q <= (others => '0');
                    rlb_q   <= '0';
                elsif i_we = '1' and sel_low = '1' then
                    secfg_q <= secfg_q or i_wdata(PMP_SEC_MMWP downto PMP_SEC_MML);
                    if rlb_q = '1' or i_any_locked = '0' then
                        rlb_q <= i_wdata(PMP_SEC_RLB);
                    end if;
                end if;
            end if;

        end process proc_mseccfg;

    end generate gen_smepmp;

    gen_no_smepmp : if not ISA_SMEPMP generate
        sel_low <= '0';
        o_known <= '0';
        secfg_q <= (others => '0');
        rlb_q   <= '0';
    end generate gen_no_smepmp;

    o_rdata <= (PMP_SEC_MML => secfg_q(PMP_SEC_MML), PMP_SEC_MMWP => secfg_q(PMP_SEC_MMWP), PMP_SEC_RLB => rlb_q,
                others => '0') when sel_low = '1' else
               (others => '0');
    o_secfg <= secfg_q;
    o_rlb   <= rlb_q;

end architecture rtl;
