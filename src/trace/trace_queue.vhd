-- =============================================================================
-- Fila de saída do codificador de trace (trace_queue)
--
-- Guarda até depth pacotes (E-Trace) ou mensagens (N-Trace) e os entrega no trace_stream_t, quatro bytes por
-- transferência, o primeiro nos bits 7 a 0 e a última transferência com last. Um pacote que não cabe é recusado, e o
-- produtor o trata como perdido.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.trace_stream_pkg.all;

entity trace_queue is
    generic (
        -- Bytes do maior pacote.
        packet_bytes : positive := 18;
        -- Pacotes guardados.
        depth : positive := 8
    );
    port (
        -- Sinal de clock.
        i_clk    : in    std_logic;
        -- Reset ativo em '1', síncrono: esvazia a fila.
        i_rst    : in    std_logic;
        -- Guarda i_bytes.
        i_push   : in    std_logic;
        -- Bytes do pacote, o primeiro nos bits 7 a 0.
        i_bytes  : in    std_logic_vector(8 * packet_bytes - 1 downto 0);
        -- Número de bytes do pacote.
        i_length : in    natural range 1 to packet_bytes;
        -- Posições livres.
        o_free   : out   natural range 0 to depth;
        -- Fluxo de saída.
        o_stream : out   trace_stream_t;
        -- O consumidor aceita a transferência.
        i_ready  : in    std_logic
    );
end entity trace_queue;

architecture rtl of trace_queue is

    -- Transferências do maior pacote.
    constant BEATS : natural := (packet_bytes + TRACE_STREAM_BYTES - 1) / TRACE_STREAM_BYTES;

    -- Pacote com folga para a última transferência.
    subtype slot_st is std_logic_vector(BEATS * TRACE_STREAM_DATA_WIDTH - 1 downto 0);

    -- Pacotes e comprimentos guardados.
    type slots_t is array (0 to depth - 1) of slot_st;
    -- Comprimentos guardados.
    type lengths_t is array (0 to depth - 1) of natural range 0 to packet_bytes;

    -- Pacotes guardados.
    signal slots_q : slots_t := (others => (others => '0'));
    -- Comprimento de cada pacote guardado.
    signal lengths_q : lengths_t := (others => 0);
    -- Posições de leitura e de escrita e ocupação.
    signal head_q : natural range 0 to depth - 1 := 0;
    -- Posição de escrita.
    signal tail_q : natural range 0 to depth - 1 := 0;
    -- Ocupação da fila.
    signal used_q : natural range 0 to depth := 0;
    -- Transferência corrente do pacote da cabeça.
    signal beat_q : natural range 0 to BEATS - 1 := 0;
    -- Bytes do pacote da cabeça que faltam.
    signal left : natural range 0 to packet_bytes;
    -- A transferência corrente é a última.
    signal last : std_logic;
    -- O pacote entra na fila neste ciclo.
    signal push : std_logic;
    -- A transferência sai neste ciclo.
    signal send : std_logic;

begin

    left <= lengths_q(head_q) - beat_q * TRACE_STREAM_BYTES when used_q /= 0 else 0;
    last <= '1' when left <= TRACE_STREAM_BYTES else '0';
    push <= '1' when i_push = '1' and used_q /= depth else '0';
    send <= '1' when used_q /= 0 and i_ready = '1' else '0';

    o_free <= depth - used_q;

    o_stream.valid <= '1' when used_q /= 0 else '0';
    o_stream.last  <= last;
    o_stream.bytes <= "11" when last = '0' or left = 0 else std_logic_vector(to_unsigned(left - 1, 2));
    o_stream.data  <= slots_q(head_q)((beat_q + 1) * TRACE_STREAM_DATA_WIDTH - 1 downto
                                      beat_q * TRACE_STREAM_DATA_WIDTH);

    proc_queue : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                head_q <= 0;
                tail_q <= 0;
                used_q <= 0;
                beat_q <= 0;
            else
                if push = '1' then
                    slots_q(tail_q)   <= std_logic_vector(resize(unsigned(i_bytes), slot_st'length));
                    lengths_q(tail_q) <= i_length;
                    tail_q            <= (tail_q + 1) mod depth;
                end if;

                if send = '1' then
                    if last = '1' then
                        head_q <= (head_q + 1) mod depth;
                        beat_q <= 0;
                    else
                        beat_q <= beat_q + 1;
                    end if;
                end if;

                if push = '1' and not (send = '1' and last = '1') then
                    used_q <= used_q + 1;
                elsif push = '0' and send = '1' and last = '1' then
                    used_q <= used_q - 1;
                end if;
            end if;
        end if;

    end process proc_queue;

end architecture rtl;
