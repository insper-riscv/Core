-- =============================================================================
-- Banco do CSR jvt (extensão Zcmt)
--
-- jvt (0x017, leitura e escrita também no modo U) guarda a base da tabela de
-- saltos, nos bits [XLEN-1:6], e o modo nos bits [5:0]. Só o modo 0 (tabela de
-- saltos) existe: o campo é WARL, lê zero e ignora a escrita, então a base é
-- sempre múltipla de 64.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.zcmt_consts.all;

entity csr_jvt_bank is
    port (
        -- Sinal de clock.
        i_clk   : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst   : in    std_logic;
        -- Endereço do CSR da instrução em EX.
        i_addr  : in    std_logic_vector(11 downto 0);
        -- Novo valor calculado pela operação CSR.
        i_wdata : in    word_st;
        -- Efetiva a escrita (instrução com efeito, válida e sem trap).
        i_we    : in    std_logic;
        -- O endereço é o de jvt.
        o_known : out   std_logic;
        -- Valor lido de jvt quando o endereço é o dele, zero nos outros.
        o_rdata : out   word_st;
        -- Base da tabela, com os bits do modo em zero.
        o_jvt   : out   word_st
    );
end entity csr_jvt_bank;

architecture rtl of csr_jvt_bank is

    -- Base guardada, sem os bits do modo.
    signal base_q : std_logic_vector(XLEN - 1 downto C_JVT_MODE_BITS) := (others => '0');
    -- O endereço é o de jvt.
    signal known : std_logic;
    -- jvt como o programa o lê.
    signal jvt : word_st;

begin

    known <= '1' when i_addr = ADDR_JVT else '0';
    jvt   <= base_q & (C_JVT_MODE_BITS - 1 downto 0 => '0');

    proc_base : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                base_q <= (others => '0');
            elsif i_we = '1' and known = '1' then
                base_q <= i_wdata(XLEN - 1 downto C_JVT_MODE_BITS);
            end if;
        end if;

    end process proc_base;

    o_known <= known;
    o_rdata <= jvt when known = '1' else (others => '0');
    o_jvt   <= jvt;

end architecture rtl;
