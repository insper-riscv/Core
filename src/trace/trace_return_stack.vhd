-- =============================================================================
-- Pilha de endereços de retorno do retorno implícito (trace_return_stack)
--
-- Pilha circular com 2**depth_bits níveis, usada pela E-Trace e pela N-Trace: a chamada empilha o endereço de retorno,
-- e a pilha cheia descarta o mais antigo, como no decodificador. Com entry_bits menor que o endereço (modo parcial),
-- só os bits baixos são guardados e comparados. Com count_only (modo de contador) nenhum endereço é guardado, e o
-- topo acompanha qualquer retorno.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity trace_return_stack is
    generic (
        -- Expoente do número de níveis.
        depth_bits : natural range 1 to 7 := 3;
        -- Bits guardados de cada endereço.
        entry_bits : positive := 32;
        -- Só conta as chamadas, sem guardar endereços.
        count_only : boolean := false
    );
    port (
        -- Sinal de clock.
        i_clk     : in    std_logic;
        -- Esvazia a pilha; vale junto com i_push.
        i_clear   : in    std_logic;
        -- Empilha i_address; junto de i_pop, troca o topo.
        i_push    : in    std_logic;
        -- Desempilha o topo.
        i_pop     : in    std_logic;
        -- Endereço de retorno da chamada.
        i_address : in    std_logic_vector(entry_bits - 1 downto 0);
        -- A pilha não está vazia.
        o_valid   : out   std_logic;
        -- Endereço no topo; sem significado com count_only.
        o_top     : out   std_logic_vector(entry_bits - 1 downto 0)
    );
end entity trace_return_stack;

architecture rtl of trace_return_stack is

    -- Número de níveis.
    constant DEPTH : natural := 2 ** depth_bits;

    -- Posição da próxima escrita.
    signal pointer_q : unsigned(depth_bits - 1 downto 0) := (others => '0');
    -- Entradas ocupadas.
    signal level_q : natural range 0 to DEPTH := 0;

begin

    proc_level : process (i_clk) is

        -- Ponteiro e ocupação depois do esvaziamento deste ciclo.
        variable pointer : unsigned(depth_bits - 1 downto 0);
        -- Ocupação em montagem.
        variable level : natural range 0 to DEPTH;

    begin

        if rising_edge(i_clk) then
            pointer := pointer_q;
            level   := level_q;

            if i_clear = '1' then
                level := 0;
            end if;

            if i_push = '1' and i_pop = '1' and level /= 0 then
                -- Troca de corrotina: o topo sai e o novo entra no lugar.
                null;
            elsif i_push = '1' then
                pointer := pointer + 1;
                if level /= DEPTH then
                    level := level + 1;
                end if;
            elsif i_pop = '1' and level /= 0 then
                pointer := pointer - 1;
                level   := level - 1;
            end if;

            pointer_q <= pointer;
            level_q   <= level;
        end if;

    end process proc_level;

    o_valid <= '1' when level_q /= 0 else '0';

    gen_addresses : if not count_only generate
        -- Endereços guardados.
        type entries_t is array (0 to DEPTH - 1) of std_logic_vector(entry_bits - 1 downto 0);
        -- Memória da pilha.
        signal entries_q : entries_t := (others => (others => '0'));
    begin

        proc_write : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                if i_push = '1' then
                    if i_pop = '1' and level_q /= 0 and i_clear = '0' then
                        entries_q(to_integer(pointer_q - 1)) <= i_address;
                    else
                        entries_q(to_integer(pointer_q)) <= i_address;
                    end if;
                end if;
            end if;

        end process proc_write;

        o_top <= entries_q(to_integer(pointer_q - 1));

    else generate
        o_top <= (others => '0');
    end generate gen_addresses;

end architecture rtl;
