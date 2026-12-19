-- ============================================================================
-- Banco do CSR mcountinhibit (0x320)
-- ============================================================================
-- Os bits 0 (mcycle) e 2 (minstret) moram aqui; os bits de 3 em diante são dos
-- contadores de eventos e moram no banco do Zihpm, que este banco seleciona por
-- o_known. Sem ISA_ZIHPM eles leem zero.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.csr_addr_consts.all;

entity csr_inhibit_bank is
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
        -- O endereço é o de mcountinhibit.
        o_known   : out   std_logic;
        -- Bits 2 a 0 registrados, que param mcycle e minstret.
        o_inhibit : out   std_logic_vector(2 downto 0);
        -- Bits 2 a 0 como o programa os lê, zero fora do endereço.
        o_rdata   : out   word_st
    );
end entity csr_inhibit_bank;

architecture rtl of csr_inhibit_bank is

    -- Valor a gravar.
    alias new_value : word_st is i_wdata;

    -- O endereço é o de mcountinhibit (faixa dos seletores de evento, índice 0).
    signal is_inhibit_addr : std_logic;
    -- Valor registrado dos bits 2 a 0 de mcountinhibit (só os bits do mask podem valer '1').
    signal inhibit_reg     : std_logic_vector(2 downto 0);
    -- Habilitação de escrita nos bits 2 a 0 de mcountinhibit.
    signal inhibit_we      : std_logic;
    -- Próximo valor dos bits 2 a 0 de mcountinhibit: o escrito, só nos bits que aceitam escrita.
    signal inhibit_nxt     : std_logic_vector(2 downto 0);

    -- Bits que aceitam escrita: CY (mcycle) e IR (minstret); o bit 1 (TM) vale sempre zero.
    constant INHIBIT_MASK : std_logic_vector(2 downto 0) := "101";

begin

    is_inhibit_addr <= to_sl(i_addr = ADDR_MCOUNTINHIBIT);
    o_known         <= is_inhibit_addr;
    o_inhibit       <= inhibit_reg;

    o_rdata(2 downto 0)          <= inhibit_reg and (2 downto 0 => is_inhibit_addr);
    o_rdata((XLEN - 1) downto 3) <= (others => '0');

    inhibit_we  <= i_we and is_inhibit_addr;
    inhibit_nxt <= new_value(2 downto 0) and INHIBIT_MASK;

    inst_inhibit_reg : entity work.generic_register
        generic map (
            data_width => inhibit_reg'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => inhibit_we,
            i_d      => inhibit_nxt,
            o_d      => inhibit_reg
        );

end architecture rtl;
