-- =============================================================================
-- Registradores do codificador de trace (trace_registers)
--
-- O bloco de 4 KiB do codificador na Trace Control Interface 1.0 (trace_control_pkg), num barramento de registradores
-- de 32 bits com leitura combinacional, como o dos periféricos: trTeControl, trTeImpl, trTeInstFeatures, os filtros,
-- o trace de dados, o carimbo de tempo, um filtro e dois comparadores. Com trTeActive em zero o componente está em
-- reset e só o próprio bit é escrito. Os modos em trTeInstFeatures só mudam com o trace de instruções desligado, e um
-- modo que o hardware não tem é lido como zero.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.utils_pkg.all;
use work.pipeline_types.all;
use work.rhti_pkg.all;
use work.etrace_pkg.all;
use work.trace_control_pkg.all;
use work.trace_encoder_pkg.all;

entity trace_registers is
    port (
        -- Sinal de clock.
        i_clk       : in    std_logic;
        -- Reset ativo em '1', síncrono.
        i_rst       : in    std_logic;
        -- Endereço da palavra dentro do componente.
        i_address   : in    std_logic_vector(TR_COMPONENT_ADDR_WIDTH - 3 downto 0);
        -- Pulso de escrita.
        i_write     : in    std_logic;
        -- Dado de escrita.
        i_data_in   : in    word_st;
        -- Dado de leitura.
        o_data_out  : out   word_st;
        -- Não há trace retido no codificador.
        i_empty     : in    std_logic;
        -- Pulso: trace perdido, ou o hart foi parado.
        i_overflow  : in    std_logic;
        -- Pulsos dos gatilhos que ligam e desligam o trace.
        i_trace_on  : in    std_logic;
        -- Sinal i_trace_off do grupo acima.
        i_trace_off : in    std_logic;
        -- Carimbo de tempo do hart.
        i_time      : in    rhti_time_st;
        -- Configuração em execução.
        o_config    : out   te_config_t;
        -- Carimbo de tempo que os pacotes levam.
        o_timestamp : out   rhti_time_st
    );
end entity trace_registers;

architecture rtl of trace_registers is

    -- O protocolo é a N-Trace.
    constant IS_NTRACE : boolean := DBG_TRACE_FORMAT = NTRACE;

    -- Estouro ou parada a informar em trTeInstStallOrOverflow.
    signal overflow_q : std_logic := '0';
    -- Unidade de tempo: ativa, contando, modo e divisor.
    signal ts_active_q : std_logic := '0';
    -- O contador de tempo anda.
    signal ts_count_q : std_logic := '0';
    -- Origem do carimbo de tempo.
    signal ts_mode_q : std_logic_vector(2 downto 0) := "000";
    -- Divisor do contador de tempo.
    signal ts_prescale_q : unsigned(1 downto 0) := "00";
    -- Contador de tempo e o do divisor.
    signal time_q : unsigned(RHTI_TIME_WIDTH - 1 downto 0) := (others => '0');
    -- Contador do divisor.
    signal tick_q : unsigned(5 downto 0) := (others => '0');
    -- Índice da palavra endereçada.
    signal word : natural range 0 to 1023;

    -- Devolve o bit quando o hardware tem o recurso.
    function implemented (
        value : std_logic;
        has   : boolean
    ) return std_logic is
    begin

        if has then
            return value;
        end if;

        return '0';

    end function implemented;

    -- Configuração depois do reset.
    constant CONFIG_RESET : te_config_t := (
        active           => '0',
        enable           => '0',
        tracing          => '0',
        inst_mode        => "000",
        triggers         => '0',
        stall            => '0',
        inhibit_source   => '0',
        ownership        => '0',
        source_on        => '0',
        source           => (others => '0'),
        sync_mode        => "00",
        sync_max         => "0000",
        modes            => TE_MODES_NONE,
        repeated_history => '0',
        all_jumps        => '0',
        extend_address   => '0',
        data_tracing     => '0',
        data_no_value    => '0',
        data_no_addr     => '0',
        data_compress    => "00",
        data_stall       => '0',
        inst_filter      => '0',
        data_filter      => '0',
        filter           => TE_FILTER_NONE,
        comparators      => (others => TE_COMPARATOR_NONE),
        time_enable      => '0'
    );

    -- Configuração registrada, já no estado de reset: um SoC sem Debug Module não tem borda de clock durante o i_rst.
    signal config_q : te_config_t := CONFIG_RESET;

begin

    word        <= to_integer(unsigned(i_address));
    o_config    <= config_q;
    o_timestamp <= i_time when ts_mode_q = TR_TS_MODE_EXTERNAL else std_logic_vector(time_q);

    proc_write : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_overflow = '1' then
                overflow_q <= '1';
            end if;

            if i_trace_on = '1' and config_q.triggers = '1' then
                config_q.tracing <= '1';
            end if;

            if i_trace_off = '1' and config_q.triggers = '1' then
                config_q.tracing <= '0';
            end if;

            if i_write = '1' and word = TR_TE_CONTROL / 4 then
                config_q.active         <= i_data_in(TR_CONTROL_ACTIVE_BIT);
                config_q.enable         <= i_data_in(TR_CONTROL_ENABLE_BIT);
                config_q.tracing        <= i_data_in(TR_TE_CONTROL_INST_TRACING_BIT);
                config_q.inst_mode      <= "000";
                if i_data_in(TR_TE_CONTROL_INST_MODE_MSB downto TR_TE_CONTROL_INST_MODE_LSB) = TR_INST_MODE_HISTORY or
                   (IS_NTRACE and i_data_in(TR_TE_CONTROL_INST_MODE_MSB downto TR_TE_CONTROL_INST_MODE_LSB) =
                                      TR_INST_MODE_BRANCH) then
                    config_q.inst_mode <= i_data_in(TR_TE_CONTROL_INST_MODE_MSB downto TR_TE_CONTROL_INST_MODE_LSB);
                end if;
                config_q.triggers       <= i_data_in(TR_TE_CONTROL_INST_TRIG_ENABLE_BIT);
                config_q.stall          <= i_data_in(TR_TE_CONTROL_STALL_ENA_BIT);
                config_q.inhibit_source <= i_data_in(TR_TE_CONTROL_INHIBIT_SRC_BIT);
                config_q.ownership        <= implemented(i_data_in(TR_TE_CONTROL_CONTEXT_BIT), IS_NTRACE);
                config_q.sync_mode      <= i_data_in(TR_TE_CONTROL_SYNC_MODE_MSB downto TR_TE_CONTROL_SYNC_MODE_LSB);
                config_q.sync_max       <= i_data_in(TR_TE_CONTROL_SYNC_MAX_MSB downto TR_TE_CONTROL_SYNC_MAX_LSB);
                if i_data_in(TR_TE_CONTROL_STALL_OR_OVERFLOW_BIT) = '1' then
                    overflow_q <= '0';
                end if;
            end if;

            if i_write = '1' and word = TR_TE_INST_FEATURES / 4 and config_q.tracing = '0' then
                config_q.modes.full_address       <= i_data_in(TR_TE_FEATURES_NO_ADDR_DIFF_BIT);
                config_q.modes.implicit_exception <= i_data_in(TR_TE_FEATURES_NO_TRAP_ADDR_BIT);
                config_q.modes.sequential_jump    <= i_data_in(TR_TE_FEATURES_SEQUENTIAL_JUMP_BIT);
                config_q.modes.implicit_return    <= implemented(i_data_in(TR_TE_FEATURES_IMPLICIT_RETURN_BIT),
                                                                 DBG_TRACE_RETURN_MODE /= NONE);
                config_q.modes.branch_prediction  <= implemented(i_data_in(TR_TE_FEATURES_BRANCH_PREDICTION_BIT),
                                                                 DBG_TRACE_BPRED_BITS > 0);
                config_q.modes.jump_target_cache  <= implemented(i_data_in(TR_TE_FEATURES_JUMP_TARGET_CACHE_BIT),
                                                                 DBG_TRACE_JTC_BITS > 0);
                config_q.repeated_history         <= implemented(i_data_in(TR_TE_FEATURES_REPEATED_HISTORY_BIT),
                                                                 IS_NTRACE);
                config_q.all_jumps                <= implemented(i_data_in(TR_TE_FEATURES_ALL_JUMPS_BIT), IS_NTRACE);
                config_q.extend_address           <= implemented(i_data_in(TR_TE_FEATURES_EXTEND_ADDR_MSB_BIT),
                                                                 IS_NTRACE);
                config_q.source                   <= i_data_in(TR_TE_FEATURES_SRC_ID_LSB + 7 downto
                                                               TR_TE_FEATURES_SRC_ID_LSB);
                -- O identificador tem 8 bits ou nenhum.
                config_q.source_on                <= or i_data_in(TR_TE_FEATURES_SRC_BITS_MSB downto
                                                                  TR_TE_FEATURES_SRC_BITS_LSB);
            end if;

            if i_write = '1' and word = TR_TE_INST_FILTERS / 4 then
                config_q.inst_filter <= i_data_in(0);
            end if;

            if i_write = '1' and word = TR_TE_DATA_FILTERS / 4 then
                config_q.data_filter <= i_data_in(0);
            end if;

            if i_write = '1' and word = TR_TE_DATA_CONTROL / 4 and DBG_TRACE_DATA then
                config_q.data_tracing  <= i_data_in(TR_TE_DATA_TRACING_BIT);
                config_q.data_stall    <= i_data_in(TR_TE_DATA_STALL_ENA_BIT);
                config_q.data_no_value <= i_data_in(TR_TE_DATA_NO_VALUE_BIT);
                config_q.data_no_addr  <= i_data_in(TR_TE_DATA_NO_ADDR_BIT);
                config_q.data_compress <= i_data_in(TR_TE_DATA_ADDR_COMPRESS_MSB downto
                                                    TR_TE_DATA_ADDR_COMPRESS_LSB);
            end if;

            if i_write = '1' and word = TR_TE_FILTER_BASE / 4 then
                config_q.filter.enable          <= i_data_in(0);
                config_q.filter.match_privilege <= i_data_in(1);
                config_q.filter.match_cause     <= i_data_in(2);
                config_q.filter.match_interrupt <= i_data_in(3);
                config_q.filter.match_first     <= i_data_in(4);
                config_q.filter.first_select    <= i_data_in(5);
                config_q.filter.match_second    <= i_data_in(8);
                config_q.filter.second_select   <= i_data_in(9);
            end if;

            if i_write = '1' and word = TR_TE_FILTER_BASE / 4 + 1 then
                config_q.filter.privileges <= i_data_in(7 downto 0);
                config_q.filter.interrupt  <= i_data_in(8);
            end if;

            if i_write = '1' and word = TR_TE_FILTER_BASE / 4 + 2 then
                config_q.filter.causes <= i_data_in;
            end if;

            for i in 0 to 1 loop
                if i_write = '1' and word = (TR_TE_COMP_BASE + i * TR_TE_FILTER_STRIDE) / 4 then
                    config_q.comparators(i).primary_input      <= i_data_in(1 downto 0);
                    config_q.comparators(i).secondary_input    <= i_data_in(3 downto 2);
                    config_q.comparators(i).primary_function   <= i_data_in(6 downto 4);
                    config_q.comparators(i).secondary_function <= i_data_in(10 downto 8);
                    config_q.comparators(i).match_mode         <= i_data_in(13 downto 12);
                    config_q.comparators(i).primary_notify     <= i_data_in(14);
                end if;
                if i_write = '1' and word = (TR_TE_COMP_BASE + i * TR_TE_FILTER_STRIDE) / 4 + 4 then
                    config_q.comparators(i).primary_match <= i_data_in;
                end if;
                if i_write = '1' and word = (TR_TE_COMP_BASE + i * TR_TE_FILTER_STRIDE) / 4 + 6 then
                    config_q.comparators(i).secondary_match <= i_data_in;
                end if;
            end loop;

            if i_write = '1' and word = TR_TS_CONTROL / 4 and DBG_TRACE_TIME_BITS > 0 then
                ts_active_q          <= i_data_in(TR_TS_ACTIVE_BIT);
                ts_count_q           <= i_data_in(TR_TS_COUNT_BIT);
                ts_mode_q            <= i_data_in(TR_TS_MODE_LSB + 2 downto TR_TS_MODE_LSB);
                ts_prescale_q        <= unsigned(i_data_in(TR_TS_PRESCALE_MSB downto TR_TS_PRESCALE_LSB));
                config_q.time_enable <= i_data_in(TR_TS_ENABLE_BIT);
            end if;

            -- Contador de tempo com o relógio do hart, dividido por 1, 4, 16 ou 64.
            if ts_active_q = '1' and ts_count_q = '1' and DBG_TRACE_TIME_BITS > 0 then
                tick_q <= tick_q + 1;
                if (tick_q and shift_right(to_unsigned(63, tick_q'length), 6 - 2 * to_integer(ts_prescale_q))) = 0 then
                    time_q <= time_q + 1;
                end if;
            end if;

            if i_write = '1' and word = TR_TS_CONTROL / 4 and i_data_in(TR_TS_RESET_BIT) = '1' then
                time_q <= (others => '0');
                tick_q <= (others => '0');
            end if;

            -- Componente desativado: tudo em reset menos a escrita do próprio bit de ativação.
            if i_rst = '1' or (config_q.active = '0' and
                               not (i_write = '1' and word = TR_TE_CONTROL / 4 and
                                    i_data_in(TR_CONTROL_ACTIVE_BIT) = '1')) then
                config_q    <= CONFIG_RESET;
                overflow_q  <= '0';
                ts_active_q <= '0';
                ts_count_q  <= '0';
                ts_mode_q   <= "000";
                time_q      <= (others => '0');
                tick_q      <= (others => '0');
            end if;
        end if;

    end process proc_write;

    proc_read : process (all) is

        -- Palavra lida.
        variable data : word_st;

    begin

        data := (others => '0');

        if word = TR_TE_CONTROL / 4 then
            data(TR_CONTROL_ACTIVE_BIT)                                               := config_q.active;
            data(TR_CONTROL_ENABLE_BIT)                                               := config_q.enable;
            data(TR_TE_CONTROL_INST_TRACING_BIT)                                      := config_q.tracing;
            data(TR_CONTROL_EMPTY_BIT)                                                := i_empty;
            data(TR_TE_CONTROL_INST_MODE_MSB downto TR_TE_CONTROL_INST_MODE_LSB)      := config_q.inst_mode;
            data(TR_TE_CONTROL_INST_TRIG_ENABLE_BIT)                                  := config_q.triggers;
            data(TR_TE_CONTROL_STALL_OR_OVERFLOW_BIT)                                 := overflow_q;
            data(TR_TE_CONTROL_STALL_ENA_BIT)                                         := config_q.stall;
            data(TR_TE_CONTROL_INHIBIT_SRC_BIT)                                       := config_q.inhibit_source;
            data(TR_TE_CONTROL_CONTEXT_BIT)                                           := config_q.ownership;
            data(TR_TE_CONTROL_SYNC_MODE_MSB downto TR_TE_CONTROL_SYNC_MODE_LSB)      := config_q.sync_mode;
            data(TR_TE_CONTROL_SYNC_MAX_MSB downto TR_TE_CONTROL_SYNC_MAX_LSB)        := config_q.sync_max;
            if IS_NTRACE then
                data(TR_TE_CONTROL_FORMAT_MSB downto TR_TE_CONTROL_FORMAT_LSB) := TR_FORMAT_NTRACE;
            end if;
        elsif word = TR_TE_IMPL / 4 then
            data := tr_impl_value(TR_COMP_ENCODER);
            data(TR_IMPL_PROTOCOL_MAJOR_LSB + 3 downto TR_IMPL_PROTOCOL_MAJOR_LSB) := x"2";
            data(TR_IMPL_PROTOCOL_MINOR_LSB + 3 downto TR_IMPL_PROTOCOL_MINOR_LSB) := x"1";
            if IS_NTRACE then
                data(TR_IMPL_PROTOCOL_MAJOR_LSB + 3 downto TR_IMPL_PROTOCOL_MAJOR_LSB) := TR_NTRACE_PROTOCOL_MAJOR;
                data(TR_IMPL_PROTOCOL_MINOR_LSB + 3 downto TR_IMPL_PROTOCOL_MINOR_LSB) := TR_NTRACE_PROTOCOL_MINOR;
            end if;
        elsif word = TR_TE_INST_FEATURES / 4 then
            data(TR_TE_FEATURES_NO_ADDR_DIFF_BIT)      := config_q.modes.full_address;
            data(TR_TE_FEATURES_NO_TRAP_ADDR_BIT)      := config_q.modes.implicit_exception;
            data(TR_TE_FEATURES_SEQUENTIAL_JUMP_BIT)   := config_q.modes.sequential_jump;
            data(TR_TE_FEATURES_IMPLICIT_RETURN_BIT)   := config_q.modes.implicit_return;
            data(TR_TE_FEATURES_BRANCH_PREDICTION_BIT) := config_q.modes.branch_prediction;
            data(TR_TE_FEATURES_JUMP_TARGET_CACHE_BIT) := config_q.modes.jump_target_cache;
            data(TR_TE_FEATURES_IMPLICIT_RETURN_MSB downto TR_TE_FEATURES_IMPLICIT_RETURN_LSB) :=
                std_logic_vector(to_unsigned(dbg_trace_return_mode_t'pos(DBG_TRACE_RETURN_MODE), 2));
            data(TR_TE_FEATURES_REPEATED_HISTORY_BIT)  := config_q.repeated_history;
            data(TR_TE_FEATURES_ALL_JUMPS_BIT)         := config_q.all_jumps;
            data(TR_TE_FEATURES_EXTEND_ADDR_MSB_BIT)   := config_q.extend_address;
            data(TR_TE_FEATURES_SRC_ID_LSB + 7 downto TR_TE_FEATURES_SRC_ID_LSB) := config_q.source;
            data(TR_TE_FEATURES_SRC_BITS_LSB + 3) := config_q.source_on;
        elsif word = TR_TE_INST_FILTERS / 4 then
            data(0) := config_q.inst_filter;
        elsif word = TR_TE_DATA_FILTERS / 4 then
            data(0) := config_q.data_filter;
        elsif word = TR_TE_DATA_CONTROL / 4 and DBG_TRACE_DATA then
            data(TR_TE_DATA_IMPLEMENTED_BIT) := '1';
            data(TR_TE_DATA_TRACING_BIT)     := config_q.data_tracing;
            data(TR_TE_DATA_STALL_ENA_BIT)   := config_q.data_stall;
            data(TR_TE_DATA_NO_VALUE_BIT)    := config_q.data_no_value;
            data(TR_TE_DATA_NO_ADDR_BIT)     := config_q.data_no_addr;
            data(TR_TE_DATA_ADDR_COMPRESS_MSB downto TR_TE_DATA_ADDR_COMPRESS_LSB) := config_q.data_compress;
        elsif word = TR_TS_CONTROL / 4 and DBG_TRACE_TIME_BITS > 0 then
            data(TR_TS_ACTIVE_BIT)                                    := ts_active_q;
            data(TR_TS_COUNT_BIT)                                     := ts_count_q;
            data(TR_TS_MODE_LSB + 2 downto TR_TS_MODE_LSB)            := ts_mode_q;
            data(TR_TS_PRESCALE_MSB downto TR_TS_PRESCALE_LSB)        := std_logic_vector(ts_prescale_q);
            data(TR_TS_ENABLE_BIT)                                    := config_q.time_enable;
            data(TR_TS_WIDTH_MSB downto TR_TS_WIDTH_LSB)              :=
                std_logic_vector(to_unsigned(DBG_TRACE_TIME_BITS, TR_TS_WIDTH_MSB - TR_TS_WIDTH_LSB + 1));
        elsif word = TR_TS_COUNTER_LOW / 4 then
            data := std_logic_vector(time_q(XLEN - 1 downto 0));
        elsif word = TR_TS_COUNTER_HIGH / 4 then
            data := std_logic_vector(resize(shift_right(time_q, XLEN), XLEN));
        end if;

        o_data_out <= data;

    end process proc_read;

end architecture rtl;
