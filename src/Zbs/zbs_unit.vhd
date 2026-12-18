-- =============================================================================
-- Unidade de execução da extensão Zbs (instruções de um bit)
--
-- A posição do bit são os log2(XLEN) bits baixos de i_b. Uma máscara com um só
-- bit em um serve às quatro operações: bclr apaga, bext lê, binv inverte e bset
-- liga o bit.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.utils_pkg.all;
use work.zbs_consts.all;

entity zbs_unit is
    port (
        -- Código de operação da instrução em EX (alu_op_st).
        i_op     : in    alu_op_st;
        -- Valor de rs1, com o adiantamento já aplicado.
        i_a      : in    word_st;
        -- Valor de rs2, ou o campo rs2 da instrução nas formas com imediato.
        i_b      : in    word_st;
        -- Resultado da instrução.
        o_result : out   word_st
    );
end entity zbs_unit;

architecture rtl of zbs_unit is

    -- Máscara com um só bit em um, na posição pedida.
    signal mask : word_st;
    -- O bit de rs1 na posição pedida.
    signal bit_value : std_logic;

begin

    mask      <= std_logic_vector(shift_left(to_unsigned(1, XLEN),
                                             to_integer(unsigned(i_b(log2_exact(XLEN) - 1 downto 0)))));
    bit_value <= '0' when (i_a and mask) = (word_st'range => '0') else '1';

    with i_op select o_result <=
        i_a and (not mask) when ZBS_BCLR,
        (XLEN - 1 downto 1 => '0') & bit_value when ZBS_BEXT,
        i_a xor mask when ZBS_BINV,
        i_a or mask when others;

end architecture rtl;
