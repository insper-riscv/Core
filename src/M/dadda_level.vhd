-- =============================================================================
-- Um nível da redução de Dadda (MUL_IMPL = ASIC_TREE)
--
-- Reduz a matriz de pontos do nível anterior com o menor número de somadores
-- completos e meios somadores que leva cada coluna à altura do nível. Em cada
-- coluna de saída vêm, nesta ordem, os pontos que passam, as somas e os vai-uns
-- da coluna anterior. O vai-um da última coluna é descartado.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.utils_pkg.all;
use work.dadda_pkg.all;

entity dadda_level is
    generic (
        -- Largura em bits de cada operando da instrução.
        data_width : positive := 32;
        -- Base do recodificador, 2 ou 4.
        radix      : positive := 4;
        -- Nível da redução, de 1 em diante.
        level      : positive := 1
    );
    port (
        -- Matriz de pontos do nível anterior.
        i_dots : in    word_array_t(0 to dot_rows(data_width, radix) - 1)((2 * data_width) - 1 downto 0);
        -- Matriz de pontos reduzida.
        o_dots : out   word_array_t(0 to dot_rows(data_width, radix) - 1)((2 * data_width) - 1 downto 0)
    );
end entity dadda_level;

architecture rtl of dadda_level is

    -- Alturas do nível anterior.
    constant PREVIOUS_LEVEL : level_t := reduce(data_width, radix, level - 1);
    -- Alturas e somadores deste nível.
    constant CURRENT_LEVEL  : level_t := reduce(data_width, radix, level);

    -- Vai-uns de cada coluna, na mesma matriz, a partir da linha zero.
    signal carries : word_array_t(0 to dot_rows(data_width, radix) - 1)((2 * data_width) - 1 downto 0);

begin

    gen_cols : for col in 0 to (2 * data_width) - 1 generate

        -- Somadores completos desta coluna.
        constant FULLS  : natural := CURRENT_LEVEL.fulls(col);
        -- Meios somadores desta coluna.
        constant HALVES : natural := CURRENT_LEVEL.halves(col);
        -- Pontos que passam sem somador.
        constant PASSES : natural := PREVIOUS_LEVEL.heights(col) - (3 * FULLS) - (2 * HALVES);
        -- Primeiro ponto de entrada que passa direto.
        constant SKIP   : natural := (3 * FULLS) + (2 * HALVES);

    begin

        gen_slots : for k in 0 to dot_rows(data_width, radix) - 1 generate

            gen_pass : if k < PASSES generate
                o_dots(k)(col) <= i_dots(SKIP + k)(col);
            elsif k < PASSES + FULLS generate
                o_dots(k)(col) <= i_dots(3 * (k - PASSES))(col) xor i_dots((3 * (k - PASSES)) + 1)(col)
                    xor i_dots((3 * (k - PASSES)) + 2)(col);
            elsif k < PASSES + FULLS + HALVES generate
                o_dots(k)(col) <= i_dots(3 * FULLS)(col) xor i_dots((3 * FULLS) + 1)(col);
            elsif col > 0 and k < CURRENT_LEVEL.heights(col) generate
                o_dots(k)(col) <= carries(k - PASSES - FULLS - HALVES)(col - 1);
            else generate
                o_dots(k)(col) <= '0';
            end generate gen_pass;

            gen_full_carry : if k < FULLS generate
                carries(k)(col) <= (i_dots(3 * k)(col) and i_dots((3 * k) + 1)(col))
                    or (i_dots((3 * k) + 2)(col) and (i_dots(3 * k)(col) xor i_dots((3 * k) + 1)(col)));
            elsif k < FULLS + HALVES generate
                carries(k)(col) <= i_dots(3 * FULLS)(col) and i_dots((3 * FULLS) + 1)(col);
            else generate
                carries(k)(col) <= '0';
            end generate gen_full_carry;

        end generate gen_slots;

    end generate gen_cols;

end architecture rtl;
