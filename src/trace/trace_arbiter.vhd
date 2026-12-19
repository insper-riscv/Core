-- =============================================================================
-- União dos fluxos de instruções e de dados do codificador (trace_arbiter)
--
-- Junta dois trace_stream_t num só, pacote a pacote: um pacote começado vai até o fim, e entre pacotes o primeiro
-- fluxo (instruções e apoio) tem prioridade sobre o segundo (dados).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.trace_stream_pkg.all;

entity trace_arbiter is
    port (
        -- Sinal de clock.
        i_clk          : in    std_logic;
        -- Reset ativo em '1', síncrono.
        i_rst          : in    std_logic;
        -- Fluxo de maior prioridade.
        i_first        : in    trace_stream_t;
        -- Aceite do primeiro fluxo.
        o_first_ready  : out   std_logic;
        -- Fluxo de menor prioridade.
        i_second       : in    trace_stream_t;
        -- Aceite do segundo fluxo.
        o_second_ready : out   std_logic;
        -- Fluxo unido.
        o_stream       : out   trace_stream_t;
        -- O destino aceita a transferência.
        i_ready        : in    std_logic
    );
end entity trace_arbiter;

architecture rtl of trace_arbiter is

    -- Um pacote está no meio.
    signal busy_q : std_logic := '0';
    -- O pacote no meio é do segundo fluxo.
    signal owner_q : std_logic := '0';
    -- O segundo fluxo está selecionado neste ciclo.
    signal second : std_logic;
    -- Fluxo selecionado.
    signal selected : trace_stream_t;

begin

    second         <= owner_q when busy_q = '1' else not i_first.valid;
    selected       <= i_second when second = '1' else i_first;
    o_stream       <= selected;
    o_first_ready  <= i_ready and not second;
    o_second_ready <= i_ready and second;

    proc_owner : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                busy_q <= '0';
            elsif selected.valid = '1' and i_ready = '1' then
                busy_q  <= not selected.last;
                owner_q <= second;
            elsif selected.valid = '1' then
                -- A transferência oferecida não pode trocar de dono antes do aceite.
                busy_q  <= '1';
                owner_q <= second;
            end if;
        end if;

    end process proc_owner;

end architecture rtl;
