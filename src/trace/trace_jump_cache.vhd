-- =============================================================================
-- Cache de destinos de salto do codificador E-Trace (trace_jump_cache)
--
-- Mapeamento direto com 2**index_bits endereços, indexado pelos bits baixos do destino, o mesmo que o decodificador
-- repete. O destino de um salto não inferível é guardado; o de um retorno implícito não pode ser, então a entrada dele
-- é invalidada. A sincronização invalida tudo.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity trace_jump_cache is
    generic (
        -- Bits do índice.
        index_bits  : natural range 1 to 7 := 4;
        -- Bits de um endereço sem os de alinhamento.
        entry_bits : positive := 31
    );
    port (
        -- Sinal de clock.
        i_clk        : in    std_logic;
        -- Invalida todas as entradas.
        i_clear      : in    std_logic;
        -- Guarda i_address.
        i_store      : in    std_logic;
        -- Invalida a entrada de i_address.
        i_invalidate : in    std_logic;
        -- Destino, sem os bits de alinhamento.
        i_address    : in    std_logic_vector(entry_bits - 1 downto 0);
        -- A entrada de i_address guarda esse destino.
        o_hit        : out   std_logic
    );
end entity trace_jump_cache;

architecture rtl of trace_jump_cache is

    -- Número de entradas.
    constant ENTRIES : natural := 2 ** index_bits;

    -- Destinos guardados.
    type entries_t is array (0 to ENTRIES - 1) of std_logic_vector(entry_bits - 1 downto 0);

    -- Memória do cache.
    signal entries_q : entries_t := (others => (others => '0'));
    -- Entradas válidas.
    signal valid_q : std_logic_vector(ENTRIES - 1 downto 0) := (others => '0');
    -- Entrada de i_address.
    signal index : natural range 0 to ENTRIES - 1;

begin

    index <= to_integer(unsigned(i_address(index_bits - 1 downto 0)));

    o_hit <= '1' when valid_q(index) = '1' and entries_q(index) = i_address else '0';

    proc_entries : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_clear = '1' then
                valid_q <= (others => '0');
            elsif i_store = '1' then
                valid_q(index)   <= '1';
                entries_q(index) <= i_address;
            elsif i_invalidate = '1' then
                valid_q(index) <= '0';
            end if;
        end if;

    end process proc_entries;

end architecture rtl;
