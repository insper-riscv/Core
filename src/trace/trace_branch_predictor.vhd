-- =============================================================================
-- Preditor de desvios do codificador E-Trace (trace_branch_predictor)
--
-- Tabela de 2**index_bits entradas de 2 bits, a mesma que o decodificador repete: um bit é a previsão e o outro o
-- último resultado, e a previsão só muda depois de dois erros seguidos. O estado inicial prevê não tomado.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity trace_branch_predictor is
    generic (
        -- Bits do índice.
        index_bits : natural range 1 to 7 := 4
    );
    port (
        -- Sinal de clock.
        i_clk     : in    std_logic;
        -- Volta todas as entradas ao estado inicial; vale antes de i_update.
        i_clear   : in    std_logic;
        -- Registra o resultado do desvio da entrada i_index.
        i_update  : in    std_logic;
        -- Entrada do desvio: os bits do endereço acima do alinhamento.
        i_index   : in    std_logic_vector(index_bits - 1 downto 0);
        -- O desvio foi tomado.
        i_taken   : in    std_logic;
        -- Previsão da entrada i_index.
        o_predict : out   std_logic
    );
end entity trace_branch_predictor;

architecture rtl of trace_branch_predictor is

    -- Número de entradas.
    constant ENTRIES : natural := 2 ** index_bits;

    -- Previsão de cada entrada.
    signal predict_q : std_logic_vector(ENTRIES - 1 downto 0) := (others => '0');
    -- Último resultado de cada entrada.
    signal last_q : std_logic_vector(ENTRIES - 1 downto 0) := (others => '1');

begin

    proc_table : process (i_clk) is

        -- Entrada endereçada.
        variable index : natural range 0 to ENTRIES - 1;

    begin

        if rising_edge(i_clk) then
            index := to_integer(unsigned(i_index));

            if i_clear = '1' then
                predict_q <= (others => '0');
                last_q    <= (others => '1');
            end if;

            if i_update = '1' then
                if i_clear = '1' then
                    -- A entrada recém-zerada: previsão '0' e último '1' diferem.
                    predict_q(index) <= i_taken;
                elsif predict_q(index) /= last_q(index) then
                    predict_q(index) <= i_taken;
                end if;
                last_q(index) <= i_taken;
            end if;
        end if;

    end process proc_table;

    o_predict <= predict_q(to_integer(unsigned(i_index)));

end architecture rtl;
