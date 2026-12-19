-- =============================================================================
-- Codificador de trace de um hart (trace_encoder)
--
-- Recebe a RHTI do núcleo, é configurado pelo bloco de registradores da Trace Control Interface e entrega os pacotes
-- da E-Trace, já encapsulados, num trace_stream_t. O SoC o instancia quando DBG_TRACE está ligado, liga o fluxo ao
-- destino (RAM, funil ou pinos) e o_stall à porta i_trace_stall do núcleo.
--
-- Com trTeInstStallEna o codificador pede a parada do hart antes de a fila encher. Sem ela, um pacote que não cabe
-- se perde: o estado é descartado, um pacote de apoio informa a perda e o trace recomeça com uma sincronização.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.utils_pkg.all;
use work.pipeline_types.all;
use work.rhti_pkg.all;
use work.etrace_pkg.all;
use work.ntrace_pkg.all;
use work.trace_control_pkg.all;
use work.trace_encoder_pkg.all;
use work.trace_stream_pkg.all;

entity trace_encoder is
    port (
        -- Clock do hart.
        i_clk      : in    std_logic;
        -- Reset ativo em '1', síncrono.
        i_rst      : in    std_logic;
        -- Interface de instruções da RHTI.
        i_rhti     : in    rhti_instr_t;
        -- Interface de dados da RHTI, lida com DBG_TRACE_DATA.
        i_rhti_data : in    rhti_data_t := RHTI_DATA_NONE;
        -- Endereço da palavra no bloco de registradores.
        i_address  : in    std_logic_vector(TR_COMPONENT_ADDR_WIDTH - 3 downto 0);
        -- Pulso de escrita no registrador.
        i_write    : in    std_logic;
        -- Dado de escrita.
        i_data_in  : in    word_st;
        -- Dado de leitura, combinacional.
        o_data_out : out   word_st;
        -- Fluxo de pacotes para o destino.
        o_stream   : out   trace_stream_t;
        -- O destino aceita a transferência.
        i_ready    : in    std_logic;
        -- Pede a parada do hart.
        o_stall    : out   std_logic
    );
end entity trace_encoder;

architecture rtl of trace_encoder is

    -- Pacotes na fila.
    constant QUEUE_DEPTH : natural := 8;
    -- Posições livres a partir das quais o hart é parado: as instruções que já estão no pipeline ainda saem.
    constant STALL_MARGIN : natural := 5;

    -- Configuração e carimbo de tempo.
    signal config : te_config_t;
    -- Sinal timestamp do grupo acima.
    signal timestamp : rhti_time_st;
    -- Evento com o carimbo de tempo do codificador e o pedido de endereço do filtro.
    signal event : rhti_instr_t;
    -- O trace de instruções está ligado neste ciclo.
    signal tracing : std_logic;
    -- O evento passa pelo filtro, e um comparador pede o endereço.
    signal filtered : std_logic;
    -- Um comparador pede o endereço desta instrução.
    signal notify : std_logic;
    -- O acesso passa pelo filtro de dados.
    signal data_filtered : std_logic;
    -- O evento entra no trace.
    signal qualified : std_logic;
    -- O trace está parado.
    signal stopping : std_logic;
    -- Não há dados por enviar.
    signal data_empty : std_logic;
    -- Fluxo dos pacotes de instrução e o aceite dele.
    signal instr_ready : std_logic;
    -- O hart deve parar por causa dos dados.
    signal data_stall : std_logic;
    -- Um pacote de dados se perdeu.
    signal data_dropped : std_logic;
    -- Pedido do algoritmo, pedido de apoio e o escolhido.
    signal request : te_request_t;
    -- Sinal support do grupo acima.
    signal support : te_request_t;
    -- Sinal selected do grupo acima.
    signal selected : te_request_t;
    -- Estado do pipeline do algoritmo.
    signal pipe_empty : std_logic;
    -- Sinal stopped do grupo acima.
    signal stopped : std_logic;
    -- Sinal stop_status do grupo acima.
    signal stop_status : std_logic_vector(1 downto 0);
    -- Carga, pacote e fila.
    signal payload : te_payload_st;
    -- Sinal bytes do grupo acima.
    signal bytes : std_logic_vector(8 * TE_PACKET_BYTES - 1 downto 0);
    -- Sinal length do grupo acima.
    signal length : natural range 1 to TE_PACKET_BYTES;
    -- Sinal push do grupo acima.
    signal push : std_logic;
    -- Sinal free do grupo acima.
    signal free : natural range 0 to QUEUE_DEPTH;
    -- Sinal stream do grupo acima.
    signal stream : trace_stream_t;
    -- Um pacote não coube na fila.
    signal lost : std_logic;
    -- Ciclo anterior com o trace ligado.
    signal tracing_q : std_logic := '0';
    -- Pacotes de apoio por enviar: início, fim e perda.
    signal start_pending_q : std_logic := '0';
    -- Sinal stop_pending_q do grupo acima.
    signal stop_pending_q : std_logic := '0';
    -- Sinal lost_pending_q do grupo acima.
    signal lost_pending_q : std_logic := '0';
    -- Um acesso a dados foi perdido e o apoio que informa isso ainda não saiu.
    signal data_lost_q : std_logic := '0';
    -- qual_status do fim.
    signal status_q : std_logic_vector(1 downto 0) := TE_QUAL_ENDED_REPORTED;
    -- O codificador perdeu pacotes e espera o apoio sair.
    signal held : std_logic;
    -- Modos dos dados no pacote de apoio.
    signal data_mode : std_logic_vector(4 downto 0);
    -- Carga e reset do componente.
    signal reset : std_logic;
    -- Sinal resync_off do grupo acima.
    signal resync_off : std_logic;
    -- Sinal empty do grupo acima.
    signal empty : std_logic;

begin

    reset <= i_rst or not config.active;

    tracing <= config.enable and (config.tracing or (config.triggers and i_rhti.trigger(RHTI_TRIGGER_ON_BIT))) and
               or config.inst_mode;

    proc_event : process (all) is

        -- Evento em montagem.
        variable rec : rhti_instr_t;

    begin

        rec           := i_rhti;
        rec.timestamp := timestamp;
        rec.trigger(RHTI_TRIGGER_NOTIFY_BIT) := i_rhti.trigger(RHTI_TRIGGER_NOTIFY_BIT) or notify;
        event <= rec;

    end process proc_event;

    qualified <= tracing and filtered and to_sl(i_rhti.trcstate = RHTI_TRCSTATE_ON) and not held;
    stopping  <= to_sl(i_rhti.trcstate /= RHTI_TRCSTATE_ON) or not tracing;
    -- Na N-Trace a mensagem sai no mesmo ciclo do evento, e a perda não pode desqualificar o evento que a causa: o
    -- laço combinacional não teria valor estável. O algoritmo se reinicia na borda por i_lost.
    held      <= lost_pending_q or (lost and to_sl(DBG_TRACE_FORMAT = ETRACE));

    inst_registers : entity work.trace_registers
        port map (
            i_clk       => i_clk,
            i_rst       => i_rst,
            i_address   => i_address,
            i_write     => i_write,
            i_data_in   => i_data_in,
            o_data_out  => o_data_out,
            i_empty     => empty,
            i_overflow  => lost or data_dropped or o_stall,
            i_trace_on  => i_rhti.trigger(RHTI_TRIGGER_ON_BIT),
            i_trace_off => i_rhti.trigger(RHTI_TRIGGER_OFF_BIT),
            i_time      => i_rhti.timestamp,
            o_config    => config,
            o_timestamp => timestamp
        );

    inst_filter : entity work.trace_filter
        port map (
            i_filter       => config.filter,
            i_first        => config.comparators(0),
            i_second       => config.comparators(1),
            i_filter_instr => config.inst_filter,
            i_filter_data  => config.data_filter,
            i_rhti         => i_rhti,
            i_daddr  => i_rhti_data.daddr,
            o_instr  => filtered,
            o_data   => data_filtered,
            o_notify => notify
        );

    gen_etrace : if DBG_TRACE_FORMAT = ETRACE generate

        inst_control : entity work.etrace_control
            port map (
                i_clk       => i_clk,
                i_rst       => reset,
                i_abort     => lost,
                i_rhti      => event,
                i_qualified => qualified,
                i_stopping  => stopping,
                i_modes     => config.modes,
                i_sync_mode => config.sync_mode,
                i_sync_max  => config.sync_max,
                o_request   => request,
                o_empty     => pipe_empty,
                o_stopped   => stopped,
                o_status    => stop_status
            );

        proc_support : process (all) is

            -- Pedido de apoio em montagem.
            variable rec : te_request_t;

        begin

            rec := TE_REQUEST_NONE;

            -- O apoio de uma perda espera a fila de dados esvaziar: o decodificador esquece os endereços e valores
            -- anteriores ao lê-lo, então os pacotes de antes da perda saem na frente dele.
            if lost_pending_q = '1' or data_lost_q = '1' then
                if data_empty = '1' then
                    rec.kind      := TE_SUPPORT;
                    rec.enabled   := tracing;
                    rec.data_lost := data_lost_q;
                    if lost_pending_q = '1' then
                        rec.status := TE_QUAL_LOST;
                    end if;
                end if;
            elsif start_pending_q = '1' then
                rec.kind    := TE_SUPPORT;
                rec.enabled := '1';
            elsif stop_pending_q = '1' and pipe_empty = '1' and data_empty = '1' then
                rec.kind   := TE_SUPPORT;
                rec.status := status_q;
            end if;

            if DBG_TRACE_FORMAT = NTRACE then
            rec := TE_REQUEST_NONE;
        end if;

        support <= rec;

        end process proc_support;

        selected   <= request when request.kind /= TE_NOTHING else support;
        resync_off <= not (or config.sync_mode);
        data_mode  <= '1' & (not (or config.data_compress)) & config.data_no_value &
                      config.data_no_addr & config.data_tracing;

        inst_payload : entity work.etrace_payload
            port map (
                i_request    => selected,
                i_modes      => config.modes,
                i_resync_off => resync_off,
                i_data_mode  => data_mode,
                o_payload    => payload
            );

        inst_packer : entity work.etrace_packer
            port map (
                i_payload   => payload,
                i_source_on => config.source_on and not config.inhibit_source,
                i_source    => config.source,
                o_bytes     => bytes,
                o_length    => length
            );

        push <= to_sl(selected.kind /= TE_NOTHING);
        lost <= to_sl(request.kind /= TE_NOTHING and free = 0);

        inst_queue : entity work.trace_queue
            generic map (
                packet_bytes => TE_PACKET_BYTES,
                depth        => QUEUE_DEPTH
            )
            port map (
                i_clk    => i_clk,
                i_rst    => reset,
                i_push   => push,
                i_bytes  => bytes,
                i_length => length,
                o_free   => free,
                o_stream => stream,
                i_ready  => instr_ready
            );

    end generate gen_etrace;

    gen_ntrace : if DBG_TRACE_FORMAT = NTRACE generate
        -- Mensagem do algoritmo e o sinal do endereço dela.
        signal message : nt_message_t;
        -- Bit de sinal do endereço.
        signal sign : std_logic;
        -- Algoritmo sem evento nem mensagem retidos.
        signal control_empty : std_logic;
        -- Mensagem empacotada.
        signal message_bytes : std_logic_vector(8 * NT_MESSAGE_BYTES - 1 downto 0);
        -- Comprimento da mensagem.
        signal message_length : natural range 1 to NT_MESSAGE_BYTES;
        -- A mensagem entra na fila.
        signal message_push : std_logic;
        -- Posições livres na fila.
        signal message_free : natural range 0 to QUEUE_DEPTH;
    begin

        inst_ntrace_control : entity work.ntrace_control
            port map (
                i_clk       => i_clk,
                i_rst       => reset,
                i_lost      => lost,
                i_rhti      => event,
                i_qualified => qualified,
                i_stopping  => stopping,
                i_config    => config,
                o_message   => message,
                o_sign      => sign,
                o_empty     => control_empty
            );

        inst_ntrace_packer : entity work.ntrace_packer
            port map (
                i_message   => message,
                i_source_on => config.source_on and not config.inhibit_source,
                i_source    => config.source,
                i_extend    => config.extend_address,
                i_sign      => sign,
                o_bytes     => message_bytes,
                o_length    => message_length
            );

        message_push <= message.valid and to_sl(message_free /= 0);
        lost         <= message.valid and to_sl(message_free = 0);

        inst_message_queue : entity work.trace_queue
            generic map (
                packet_bytes => NT_MESSAGE_BYTES,
                depth        => QUEUE_DEPTH
            )
            port map (
                i_clk    => i_clk,
                i_rst    => reset,
                i_push   => message_push,
                i_bytes  => message_bytes,
                i_length => message_length,
                o_free   => message_free,
                o_stream => stream,
                i_ready  => instr_ready
            );

        free       <= message_free;
        pipe_empty <= control_empty;

    end generate gen_ntrace;

    gen_data : if DBG_TRACE_DATA generate
        -- Carga, pacote e fila dos dados.
        signal data_payload : te_payload_st;
        -- Bytes do pacote de dados.
        signal data_bytes : std_logic_vector(8 * TE_PACKET_BYTES - 1 downto 0);
        -- Comprimento do pacote de dados.
        signal data_length : natural range 1 to TE_PACKET_BYTES;
        -- O acesso deste ciclo entra no trace de dados.
        signal wanted : std_logic;
        -- O pacote de dados entra na fila.
        signal data_push : std_logic;
        -- Posições livres na fila de dados.
        signal data_free : natural range 0 to QUEUE_DEPTH;
        -- Fluxo dos pacotes de dados.
        signal data_stream : trace_stream_t;
        -- Aceite do fluxo dos dados.
        signal data_ready : std_logic;
        -- Endereços anteriores a esquecer: um começo ou uma perda.
        signal restart : std_logic;
    begin

        wanted       <= i_rhti_data.dretire and config.data_tracing and config.enable and data_filtered and
                        to_sl(i_rhti.trcstate = RHTI_TRCSTATE_ON) and not (held or data_lost_q);
        data_push    <= wanted and to_sl(data_free /= 0);
        data_dropped <= wanted and to_sl(data_free = 0);
        restart      <= reset or not config.data_tracing or data_dropped or start_pending_q or lost_pending_q or
                        data_lost_q;

        inst_data : entity work.etrace_data
            port map (
                i_clk        => i_clk,
                i_restart    => restart,
                i_data       => i_rhti_data,
                i_sent       => data_push,
                i_no_value   => config.data_no_value,
                i_no_address => config.data_no_addr,
                i_difference => or config.data_compress,
                o_payload    => data_payload
            );

        inst_data_packer : entity work.etrace_packer
            port map (
                i_payload   => data_payload,
                i_source_on => config.source_on and not config.inhibit_source,
                i_source    => config.source,
                o_bytes     => data_bytes,
                o_length    => data_length
            );

        inst_data_queue : entity work.trace_queue
            generic map (
                packet_bytes => TE_PACKET_BYTES,
                depth        => QUEUE_DEPTH
            )
            port map (
                i_clk    => i_clk,
                i_rst    => reset,
                i_push   => data_push,
                i_bytes  => data_bytes,
                i_length => data_length,
                o_free   => data_free,
                o_stream => data_stream,
                i_ready  => data_ready
            );

        inst_arbiter : entity work.trace_arbiter
            port map (
                i_clk          => i_clk,
                i_rst          => reset,
                i_first        => stream,
                o_first_ready  => instr_ready,
                i_second       => data_stream,
                o_second_ready => data_ready,
                o_stream       => o_stream,
                i_ready        => i_ready
            );

        data_empty <= not data_stream.valid;
        data_stall <= config.data_stall and config.data_tracing and to_sl(data_free <= STALL_MARGIN);

    else generate
        o_stream     <= stream;
        instr_ready  <= i_ready;
        data_empty   <= '1';
        data_stall   <= '0';
        data_dropped <= '0';
    end generate gen_data;

    o_stall <= (config.stall and tracing and to_sl(free <= STALL_MARGIN)) or data_stall;
    empty   <= pipe_empty and data_empty and not stream.valid and
               not (start_pending_q or stop_pending_q or lost_pending_q or data_lost_q);

    proc_support_state : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if reset = '1' then
                tracing_q       <= '0';
                start_pending_q <= '0';
                stop_pending_q  <= '0';
                lost_pending_q  <= '0';
                data_lost_q     <= '0';
            else
                tracing_q <= tracing;

                -- O apoio sai quando há lugar e o algoritmo não usa a fila neste ciclo.
                if request.kind = TE_NOTHING and support.kind = TE_SUPPORT and free /= 0 then
                    data_lost_q <= '0';
                    if lost_pending_q = '1' then
                        lost_pending_q  <= '0';
                        start_pending_q <= '0';
                    elsif data_lost_q = '1' then
                        null;
                    elsif start_pending_q = '1' then
                        start_pending_q <= '0';
                    else
                        stop_pending_q <= '0';
                    end if;
                end if;

                if tracing = '1' and tracing_q = '0' then
                    start_pending_q <= '1';
                    status_q        <= TE_QUAL_ENDED_REPORTED;
                elsif tracing = '0' and tracing_q = '1' then
                    stop_pending_q <= '1';
                end if;

                if stopped = '1' then
                    status_q <= stop_status;
                end if;

                if lost = '1' then
                    lost_pending_q <= '1';
                end if;

                if data_dropped = '1' then
                    data_lost_q <= '1';
                end if;

                -- A N-Trace não tem pacote de apoio.
                if DBG_TRACE_FORMAT = NTRACE then
                    start_pending_q <= '0';
                    stop_pending_q  <= '0';
                    lost_pending_q  <= '0';
                end if;
            end if;
        end if;

    end process proc_support_state;

end architecture rtl;
