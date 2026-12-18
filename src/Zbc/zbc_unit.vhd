-- =============================================================================
-- Unidade de multiplicação sem transporte (Zbc e Zbkc)
--
-- Calcula combinacionalmente o produto sem transporte de 2 x XLEN bits, o OU
-- exclusivo dos deslocamentos de rs1 escolhidos pelos bits de rs2, e devolve
-- uma fatia dele:
--   clmul  : bits XLEN-1 a 0
--   clmulh : bits 2*XLEN-1 a XLEN
--   clmulr : bits 2*XLEN-2 a XLEN-1
-- Todos os termos são sempre somados, então a latência não depende do dado,
-- como a Zbkc exige.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.zbc_consts.all;

entity zbc_unit is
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
end entity zbc_unit;

architecture rtl of zbc_unit is

    -- Produto sem transporte de rs1 por rs2.
    signal product : std_logic_vector((2 * XLEN) - 1 downto 0);

begin

    proc_product : process (i_a, i_b) is

        -- OU exclusivo dos termos já somados.
        variable acc : std_logic_vector((2 * XLEN) - 1 downto 0);

    begin

        acc := (others => '0');

        for i in 0 to XLEN - 1 loop
            acc(i + XLEN - 1 downto i) := acc(i + XLEN - 1 downto i) xor (i_a and (i_a'range => i_b(i)));
        end loop;

        product <= acc;

    end process proc_product;

    with i_op select o_result <=
        product(XLEN - 1 downto 0) when ZBC_CLMUL,
        product((2 * XLEN) - 2 downto XLEN - 1) when ZBC_CLMULR,
        product((2 * XLEN) - 1 downto XLEN) when others;

end architecture rtl;
