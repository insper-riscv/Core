-- =============================================================================
-- Geometria da árvore de redução do multiplicador (MUL_IMPL = ASIC_TREE)
--
-- Funções de elaboração que descrevem a matriz de pontos dos produtos parciais
-- e de cada nível da redução de Dadda. A matriz tem 2 * data_width colunas e o
-- ponto K da coluna C fica em dots(K)(C). Os produtos parciais de um dígito são
-- linhas de data_width + 2 bits, deslocadas de log2(radix) colunas, com o bit
-- de sinal invertido e uma constante no lugar da extensão de sinal.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package dadda_pkg is

    -- Maior número de colunas que a matriz admite (operandos de até 64 bits).
    constant MAX_COLUMNS : positive := 128;

    -- Alturas de todas as colunas depois de um nível e os somadores que o nível usou em cada uma.
    type level_t is record
        heights : integer_vector(0 to MAX_COLUMNS - 1);
        fulls   : integer_vector(0 to MAX_COLUMNS - 1);
        halves  : integer_vector(0 to MAX_COLUMNS - 1);
    end record level_t;

    -- Número de produtos parciais: um por dígito do multiplicador de data_width + 1 bits.

    function partial_count (data_width : positive; radix : positive) return positive;

    -- Índice do primeiro produto parcial que alcança a coluna col.

    function first_partial (data_width : positive; radix : positive; col : natural) return natural;

    -- Quantos produtos parciais alcançam a coluna col.

    function partial_dots (data_width : positive; radix : positive; col : natural) return natural;

    -- Quantos bits de correção do complemento de dois (0 ou 1) entram na coluna col.

    function correction_dots (data_width : positive; radix : positive; col : natural) return natural;

    -- Constante que substitui a extensão de sinal: menos a soma dos pesos dos bits de sinal invertidos.

    function sign_constant (data_width : positive; radix : positive) return std_logic_vector;

    -- Matriz inicial (nível 0).

    function initial_level (data_width : positive; radix : positive) return level_t;

    -- Altura máxima da matriz inicial, o número de linhas de pontos.

    function dot_rows (data_width : positive; radix : positive) return positive;

    -- Número de níveis de redução até restarem duas linhas.

    function level_count (data_width : positive; radix : positive) return natural;

    -- Estado depois dos níveis 1 a level: as alturas resultantes e os somadores do nível level.

    function reduce (data_width : positive; radix : positive; level : natural) return level_t;

end package dadda_pkg;

package body dadda_pkg is

    function partial_count (data_width : positive; radix : positive) return positive is
    begin

        return (data_width + (radix / 2)) / (radix / 2);

    end function partial_count;

    function first_partial (data_width : positive; radix : positive; col : natural) return natural is

        -- Coluna mais alta que o produto parcial 0 ocupa.
        constant TOP : natural := data_width + 1;

    begin

        if col <= TOP then
            return 0;
        end if;

        return (col - TOP + (radix / 2) - 1) / (radix / 2);

    end function first_partial;

    function partial_dots (data_width : positive; radix : positive; col : natural) return natural is

        -- Último produto parcial que começa até a coluna col.
        variable last : integer;

    begin

        last := col / (radix / 2);
        if last > partial_count(data_width, radix) - 1 then
            last := partial_count(data_width, radix) - 1;
        end if;

        if last < first_partial(data_width, radix, col) then
            return 0;
        end if;

        return last - first_partial(data_width, radix, col) + 1;

    end function partial_dots;

    function correction_dots (data_width : positive; radix : positive; col : natural) return natural is
    begin

        -- No radix 4 cada dígito pode ser negativo; no radix 2 só o último, o do bit de sinal.
        if radix = 4 then
            if col mod 2 = 0 and col / 2 < partial_count(data_width, radix) then
                return 1;
            end if;
        elsif col = partial_count(data_width, radix) - 1 then
            return 1;
        end if;

        return 0;

    end function correction_dots;

    function sign_constant (data_width : positive; radix : positive) return std_logic_vector is

        -- Constante acumulada.
        variable total : unsigned((2 * data_width) - 1 downto 0);
        -- Coluna do bit de sinal de um produto parcial.
        variable sign  : natural;

    begin

        total := (others => '0');
        for i in 0 to partial_count(data_width, radix) - 1 loop
            sign := data_width + 1 + (i * (radix / 2));
            if sign < 2 * data_width then
                total := total - shift_left(to_unsigned(1, 2 * data_width), sign);
            end if;
        end loop;

        return std_logic_vector(total);

    end function sign_constant;

    function initial_level (data_width : positive; radix : positive) return level_t is

        -- Constante de extensão de sinal.
        constant SIGNS  : std_logic_vector((2 * data_width) - 1 downto 0) := sign_constant(data_width, radix);
        -- Matriz inicial.
        variable result : level_t;

    begin

        result.heights := (others => 0);
        result.fulls   := (others => 0);
        result.halves  := (others => 0);
        for col in 0 to (2 * data_width) - 1 loop
            result.heights(col) := partial_dots(data_width, radix, col) + correction_dots(data_width, radix, col);
            if SIGNS(col) = '1' then
                result.heights(col) := result.heights(col) + 1;
            end if;
        end loop;

        return result;

    end function initial_level;

    function dot_rows (data_width : positive; radix : positive) return positive is

        -- Matriz inicial.
        constant FIRST : level_t := initial_level(data_width, radix);
        -- Maior altura encontrada; a redução precisa de pelo menos duas linhas.
        variable rows  : positive;

    begin

        rows := 2;
        for col in 0 to (2 * data_width) - 1 loop
            if FIRST.heights(col) > rows then
                rows := FIRST.heights(col);
            end if;
        end loop;

        return rows;

    end function dot_rows;

    function level_count (data_width : positive; radix : positive) return natural is

        -- Linhas da matriz inicial.
        constant ROWS   : positive := dot_rows(data_width, radix);
        -- Altura da sequência de Dadda (2, 3, 4, 6, 9, 13, 19, 28, 42, ...).
        variable target : natural;
        -- Níveis contados.
        variable levels : natural;

    begin

        target := 2;
        levels := 0;
        while target < ROWS loop
            target := (target * 3) / 2;
            levels := levels + 1;
        end loop;

        return levels;

    end function level_count;

    function reduce (data_width : positive; radix : positive; level : natural) return level_t is

        -- Níveis da árvore inteira.
        constant LEVELS : natural := level_count(data_width, radix);
        -- Estado da redução.
        variable state  : level_t;
        -- Altura alvo do nível em curso.
        variable target : natural;
        -- Vai-uns que chegam da coluna anterior.
        variable carry  : natural;
        -- Bits da coluna com os vai-uns.
        variable total  : natural;
        -- Excesso sobre o alvo.
        variable excess : natural;

    begin

        state := initial_level(data_width, radix);
        for l in 1 to level loop
            target := 2;
            for j in 1 to LEVELS - l loop
                target := (target * 3) / 2;
            end loop;
            carry := 0;
            for col in 0 to (2 * data_width) - 1 loop
                total  := state.heights(col) + carry;
                excess := 0;
                if total > target then
                    excess := total - target;
                end if;
                state.fulls(col)   := excess / 2;
                state.halves(col)  := excess mod 2;
                state.heights(col) := total - excess;
                carry              := state.fulls(col) + state.halves(col);
            end loop;
        end loop;

        return state;

    end function reduce;

end package body dadda_pkg;
