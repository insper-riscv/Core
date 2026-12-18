-- =============================================================================
-- Unidade de execução da extensão Zba (geração de endereços)
--
-- Calcula combinacionalmente rd = (rs1 << N) + rs2, com N igual a 1, 2 ou 3
-- conforme o código de operação (sh1add, sh2add e sh3add). O deslocamento é
-- fixo, só um seletor, e a soma usa o somador do Common-Components.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.zba_consts.all;

entity zba_unit is
    port (
        -- Código de operação da instrução em EX (alu_op_st).
        i_op     : in    alu_op_st;
        -- Valor de rs1, com o adiantamento já aplicado.
        i_a      : in    word_st;
        -- Valor de rs2, com o adiantamento já aplicado.
        i_b      : in    word_st;
        -- Resultado da instrução.
        o_result : out   word_st
    );
end entity zba_unit;

architecture rtl of zba_unit is

    -- rs1 deslocado de 1, 2 ou 3 posições à esquerda.
    signal shifted : word_st;

begin

    shifted <= i_a(XLEN - 2 downto 0) & "0" when i_op = ZBA_SH1ADD else
               i_a(XLEN - 3 downto 0) & "00" when i_op = ZBA_SH2ADD else
               i_a(XLEN - 4 downto 0) & "000";

    inst_adder : entity work.adder
        generic map (
            data_width => word_st'length
        )
        port map (
            i_a => shifted,
            i_b => i_b,
            o_d => o_result
        );

end architecture rtl;
