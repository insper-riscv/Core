-- =============================================================================
-- Multiplicador pelo operador `*` com pipeline (MUL_IMPL = FPGA_DSP e ASIC_SYNTH)
--
-- Mesma interface e mesmo contrato dos demais multiplicadores: o produto com
-- sinal de dois operandos de data_width + 1 bits (o bit a mais é a extensão de
-- sinal que o multdiv escolhe pela instrução), dividido em parte baixa e parte
-- alta de data_width bits, com um pulso de término.
--
-- O `*` é a referência dos outros circuitos. Depois dos registradores de
-- operando vêm `stages` registradores em série: na FPGA_DSP são dois, que a
-- síntese puxa para dentro do bloco DSP; no ASIC_SYNTH o número é livre e o
-- aproveitamento deles depende do retiming da ferramenta. A latência é de
-- stages + 1 ciclos (ver mul_pipe_ctrl).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;

entity dsp_multiplier_rv32 is
    generic (
        -- Largura em bits de cada operando da instrução.
        data_width : positive := XLEN;
        -- Registradores entre os operandos registrados e o resultado.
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
end entity dsp_multiplier_rv32;

architecture rtl of dsp_multiplier_rv32 is

    -- Largura do produto entregue (os dois bits acima dele só repetem o sinal).
    constant PRODUCT_WIDTH : positive := 2 * data_width;

    -- Habilita os registradores de operando.
    signal load    : std_logic;
    -- Operandos registrados.
    signal a_q     : std_logic_vector(data_width downto 0);
    -- Segundo operando registrado.
    signal b_q     : std_logic_vector(data_width downto 0);
    -- Produto com sinal de largura completa.
    signal full    : signed((2 * data_width) + 1 downto 0);
    -- Produto na entrada da cadeia de registradores e na saída de cada um.
    signal chain_q : std_logic_vector(((stages + 1) * PRODUCT_WIDTH) - 1 downto 0);

begin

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

    full <= signed(a_q) * signed(b_q);

    chain_q(PRODUCT_WIDTH - 1 downto 0) <= std_logic_vector(full(PRODUCT_WIDTH - 1 downto 0));

    gen_pipe : for i in 1 to stages generate

        inst_stage : entity work.generic_register
            generic map (data_width => PRODUCT_WIDTH)
            port map (
                i_d      => chain_q((i * PRODUCT_WIDTH) - 1 downto (i - 1) * PRODUCT_WIDTH),
                o_d      => chain_q(((i + 1) * PRODUCT_WIDTH) - 1 downto i * PRODUCT_WIDTH),
                i_enable => '1',
                i_clk    => i_clk,
                i_rst    => i_rst
            );

    end generate gen_pipe;

    o_result_lo <= chain_q((stages * PRODUCT_WIDTH) + data_width - 1 downto stages * PRODUCT_WIDTH);
    o_result_hi <= chain_q(((stages + 1) * PRODUCT_WIDTH) - 1 downto (stages * PRODUCT_WIDTH) + data_width);

end architecture rtl;
