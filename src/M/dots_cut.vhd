-- =============================================================================
-- Corte de pipeline da matriz de pontos (MUL_IMPL = ASIC_TREE)
--
-- Com registered verdadeiro, registra a matriz inteira; falso, só a repassa.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.utils_pkg.all;

entity dots_cut is
    generic (
        -- Número de linhas da matriz.
        rows       : positive := 2;
        -- Número de colunas da matriz.
        width      : positive := 64;
        -- Verdadeiro insere o registrador.
        registered : boolean  := true
    );
    port (
        -- Sinal de clock do sistema.
        i_clk  : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst  : in    std_logic;
        -- Matriz de entrada.
        i_dots : in    word_array_t(0 to rows - 1)(width - 1 downto 0);
        -- Matriz de saída.
        o_dots : out   word_array_t(0 to rows - 1)(width - 1 downto 0)
    );
end entity dots_cut;

architecture rtl of dots_cut is

begin

    gen_register : if registered generate

        gen_rows : for i in 0 to rows - 1 generate

            inst_row : entity work.generic_register
                generic map (data_width => width)
                port map (i_d => i_dots(i), o_d => o_dots(i), i_enable => '1', i_clk => i_clk, i_rst => i_rst);

        end generate gen_rows;

    else generate
        o_dots <= i_dots;
    end generate gen_register;

end architecture rtl;
