-- =============================================================================
-- Multiplicador em árvore com cortes de pipeline explícitos (MUL_IMPL = ASIC_TREE)
--
-- Mesma interface e mesmo contrato dos demais multiplicadores. O caminho é:
-- registradores de operando, produtos parciais (partial_products), redução de
-- Dadda (um dadda_level por nível), somador final, que a síntese escolhe, e
-- registrador do produto. A latência é de stages + 1 ciclos (ver mul_pipe_ctrl).
--
-- Os cortes, além do registrador do produto, entram conforme stages:
--   2: antes do somador final;
--   3: também depois dos produtos parciais;
--   4: também no meio da árvore.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.utils_pkg.all;
use work.dadda_pkg.all;

entity tree_multiplier is
    generic (
        -- Largura em bits de cada operando da instrução.
        data_width : positive := XLEN;
        -- Base do recodificador dos produtos parciais, 2 ou 4.
        radix      : positive := 4;
        -- Estágios de pipeline, de 1 a 4.
        stages     : positive := 2
    );
    port (
        -- Sinal de clock do sistema.
        i_clk          : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst          : in    std_logic;
        -- Pulso de início da multiplicação no estágio EX.
        i_start        : in    std_logic;
        -- Pulso que interrompe a operação em curso e volta ao repouso, sem produzir o_done (resultado já conhecido).
        i_abort        : in    std_logic := '0';
        -- Multiplicando estendido em um bit (rs1).
        i_multiplicand : in    std_logic_vector(data_width downto 0);
        -- Multiplicador estendido em um bit (rs2).
        i_multiplier   : in    std_logic_vector(data_width downto 0);
        -- Parte baixa do produto (resultado da instrução MUL).
        o_result_lo    : out   std_logic_vector(data_width - 1 downto 0);
        -- Parte alta do produto (resultado de MULH, MULHSU e MULHU).
        o_result_hi    : out   std_logic_vector(data_width - 1 downto 0);
        -- Pulso de 1 ciclo indicando que o produto está pronto.
        o_done         : out   std_logic;
        -- Indica que o multiplicador está ocupado processando uma operação.
        o_busy         : out   std_logic
    );
end entity tree_multiplier;

architecture rtl of tree_multiplier is

    -- Linhas da matriz de pontos.
    constant ROWS       : positive := dot_rows(data_width, radix);
    -- Colunas da matriz de pontos.
    constant WIDTH      : positive := 2 * data_width;
    -- Níveis da árvore.
    constant LEVELS     : natural  := level_count(data_width, radix);
    -- Nível depois do qual fica o corte do meio da árvore.
    constant MID_LEVEL  : natural  := LEVELS / 2;

    -- Matrizes de todos os níveis.
    type tree_t is array (natural range <>) of word_array_t(0 to ROWS - 1)(WIDTH - 1 downto 0);

    -- Habilita os registradores de operando.
    signal load     : std_logic;
    -- Operandos registrados.
    signal a_q      : std_logic_vector(data_width downto 0);
    -- Segundo operando registrado.
    signal b_q      : std_logic_vector(data_width downto 0);
    -- Matriz dos produtos parciais.
    signal partials : word_array_t(0 to ROWS - 1)(WIDTH - 1 downto 0);
    -- Entrada de cada nível (0 é a dos produtos parciais, depois do corte).
    signal nodes    : tree_t(0 to LEVELS);
    -- Saída de cada nível, antes do corte.
    signal reduced  : tree_t(1 to LEVELS);
    -- Duas linhas que o somador final soma.
    signal final_q  : word_array_t(0 to ROWS - 1)(WIDTH - 1 downto 0);
    -- Saída do somador final.
    signal sum      : std_logic_vector(WIDTH - 1 downto 0);
    -- Produto registrado.
    signal product  : std_logic_vector(WIDTH - 1 downto 0);

begin

    assert radix = 2 or radix = 4
        report "tree_multiplier: radix aceita 2 ou 4"
        severity failure;

    assert stages <= 4
        report "tree_multiplier: stages aceita 1 a 4"
        severity failure;

    assert 2 * data_width <= MAX_COLUMNS
        report "tree_multiplier: data_width aceita no maximo 64"
        severity failure;

    inst_ctrl : entity work.mul_pipe_ctrl
        generic map (stages => stages)
        port map (
            i_clk   => i_clk,
            i_rst   => i_rst,
            i_start => i_start,
            i_abort => i_abort,
            o_load  => load,
            o_done  => o_done,
            o_busy  => o_busy
        );

    inst_a : entity work.generic_register
        generic map (data_width => data_width + 1)
        port map (i_d => i_multiplicand, o_d => a_q, i_enable => load, i_clk => i_clk, i_rst => i_rst);

    inst_b : entity work.generic_register
        generic map (data_width => data_width + 1)
        port map (i_d => i_multiplier, o_d => b_q, i_enable => load, i_clk => i_clk, i_rst => i_rst);

    inst_partials : entity work.partial_products
        generic map (
            data_width => data_width,
            radix      => radix
        )
        port map (
            i_multiplicand => a_q,
            i_multiplier   => b_q,
            o_dots         => partials
        );

    inst_cut_partials : entity work.dots_cut
        generic map (
            rows       => ROWS,
            width      => WIDTH,
            registered => stages >= 3
        )
        port map (i_clk => i_clk, i_rst => i_rst, i_dots => partials, o_dots => nodes(0));

    gen_levels : for l in 1 to LEVELS generate

        inst_level : entity work.dadda_level
            generic map (
                data_width => data_width,
                radix      => radix,
                level      => l
            )
            port map (i_dots => nodes(l - 1), o_dots => reduced(l));

        inst_cut_mid : entity work.dots_cut
            generic map (
                rows       => ROWS,
                width      => WIDTH,
                registered => stages = 4 and l = MID_LEVEL
            )
            port map (i_clk => i_clk, i_rst => i_rst, i_dots => reduced(l), o_dots => nodes(l));

    end generate gen_levels;

    inst_cut_final : entity work.dots_cut
        generic map (
            rows       => ROWS,
            width      => WIDTH,
            registered => stages >= 2
        )
        port map (i_clk => i_clk, i_rst => i_rst, i_dots => nodes(LEVELS), o_dots => final_q);

    inst_adder : entity work.adder
        generic map (data_width => WIDTH)
        port map (i_a => final_q(0), i_b => final_q(1), o_d => sum);

    inst_product : entity work.generic_register
        generic map (data_width => WIDTH)
        port map (i_d => sum, o_d => product, i_enable => '1', i_clk => i_clk, i_rst => i_rst);

    o_result_lo <= product(data_width - 1 downto 0);
    o_result_hi <= product(WIDTH - 1 downto data_width);

end architecture rtl;
