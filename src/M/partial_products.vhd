-- =============================================================================
-- Produtos parciais do multiplicador em árvore (MUL_IMPL = ASIC_TREE)
--
-- Monta a matriz de pontos do produto com sinal de dois operandos de
-- data_width + 1 bits, módulo 2 ** (2 * data_width). No radix 4 cada par de
-- bits do multiplicador é um dígito Booth (0, +-M, +-2M); no radix 2 cada bit é
-- uma linha (0 ou M), e a do bit de sinal é negada. A posição de cada ponto
-- segue o dadda_pkg.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.muldiv_consts.all;
use work.dadda_pkg.all;

entity partial_products is
    generic (
        -- Largura em bits de cada operando da instrução.
        data_width : positive := 32;
        -- Base do recodificador, 2 ou 4.
        radix      : positive := 4
    );
    port (
        -- Multiplicando estendido em um bit.
        i_multiplicand : in    std_logic_vector(data_width downto 0);
        -- Multiplicador estendido em um bit.
        i_multiplier   : in    std_logic_vector(data_width downto 0);
        -- Matriz de pontos: o ponto K da coluna C em o_dots(K)(C).
        o_dots         : out   word_array_t(0 to dot_rows(data_width, radix) - 1)((2 * data_width) - 1 downto 0)
    );
end entity partial_products;

architecture rtl of partial_products is

    -- Bits do multiplicador consumidos por linha.
    constant STEP  : positive := radix / 2;
    -- Número de linhas.
    constant COUNT : positive := partial_count(data_width, radix);
    -- Constante que substitui a extensão de sinal das linhas.
    constant SIGNS : std_logic_vector((2 * data_width) - 1 downto 0) := sign_constant(data_width, radix);

    -- Seleção de cada linha.
    type digits_t is array (0 to COUNT - 1) of booth_sel_st;

    -- Dígito de cada linha.
    signal digits : digits_t;
    -- Multiplicador estendido para um número inteiro de dígitos, com o zero à direita.
    signal q_ext : std_logic_vector(COUNT * STEP downto 0);
    -- Parcela de cada dígito, com o bit de sinal ainda não invertido.
    signal rows  : word_array_t(0 to COUNT - 1)(data_width + 1 downto 0);
    -- Bit que completa o complemento de dois de cada parcela.
    signal negs  : std_logic_vector(0 to COUNT - 1);

begin

    q_ext <= std_logic_vector(resize(signed(i_multiplier), COUNT * STEP)) & '0';

    gen_rows : for i in 0 to COUNT - 1 generate

        gen_radix4 : if radix = 4 generate
            digits(i) <= booth_recode(q_ext((2 * i) + 2 downto 2 * i));
        elsif i = COUNT - 1 generate
            -- O bit de sinal do multiplicador tem peso negativo: a linha é sempre negada, de M ou de zero.
            digits(i) <= '1' & '0' & q_ext(i + 1);
        else generate
            digits(i) <= '0' & '0' & q_ext(i + 1);
        end generate gen_radix4;

        rows(i) <= booth_addend(i_multiplicand, digits(i));
        negs(i) <= digits(i)(BOOTH_NEG);

    end generate gen_rows;

    gen_cols : for col in 0 to (2 * data_width) - 1 generate

        -- Pontos de produtos parciais, de correção e de constante desta coluna.
        constant PARTIALS    : natural := partial_dots(data_width, radix, col);
        -- Pontos de correção desta coluna.
        constant CORRECTIONS : natural := correction_dots(data_width, radix, col);
        -- Pontos da constante desta coluna.
        constant CONSTANTS   : natural := pick(SIGNS(col) = '1', 1, 0);
        -- Primeira linha que alcança a coluna.
        constant FIRST       : natural := first_partial(data_width, radix, col);

    begin

        gen_slots : for k in 0 to dot_rows(data_width, radix) - 1 generate

            gen_partial : if k < PARTIALS generate
                -- Linha e bit que este ponto copia.
                constant ROW : natural := FIRST + k;
                -- Bit da linha que cai nesta coluna.
                constant POS : natural := col - ((FIRST + k) * STEP);
            begin

                gen_sign_bit : if POS = data_width + 1 generate
                    o_dots(k)(col) <= not rows(ROW)(POS);
                else generate
                    o_dots(k)(col) <= rows(ROW)(POS);
                end generate gen_sign_bit;

            elsif k < PARTIALS + CORRECTIONS generate
                o_dots(k)(col) <= negs(col / STEP);
            elsif k < PARTIALS + CORRECTIONS + CONSTANTS generate
                o_dots(k)(col) <= '1';
            else generate
                o_dots(k)(col) <= '0';
            end generate gen_partial;

        end generate gen_slots;

    end generate gen_cols;

end architecture rtl;
