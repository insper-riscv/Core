-- =============================================================================
-- Configuração em execução do codificador de trace (trace_encoder_pkg)
--
-- O que os registradores da Trace Control Interface entregam aos blocos do codificador, comum à E-Trace e à N-Trace.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.etrace_pkg.all;

package trace_encoder_pkg is

    -- Um comparador de filtro: os campos de trTeCompControl e os dois valores.
    type te_comparator_t is record
        -- Entrada comparada pelo primário e pelo secundário: iaddr, context, tval ou daddr.
        primary_input   : std_logic_vector(1 downto 0);
        secondary_input : std_logic_vector(1 downto 0);
        -- Funções de comparação.
        primary_function   : std_logic_vector(2 downto 0);
        secondary_function : std_logic_vector(2 downto 0);
        -- Como os dois resultados se combinam.
        match_mode : std_logic_vector(1 downto 0);
        -- O casamento do primário pede um pacote com o endereço.
        primary_notify : std_logic;
        -- Valores de comparação.
        primary_match   : word_st;
        secondary_match : word_st;
    end record te_comparator_t;

    -- Comparador sem função escolhida.
    constant TE_COMPARATOR_NONE : te_comparator_t := (
        primary_input      => "00",
        secondary_input    => "00",
        primary_function   => "000",
        secondary_function => "000",
        match_mode         => "00",
        primary_notify     => '0',
        primary_match      => (others => '0'),
        secondary_match    => (others => '0')
    );

    -- Os dois comparadores do filtro.
    type te_comparators_t is array (0 to 1) of te_comparator_t;

    -- O filtro 0.
    type te_filter_t is record
        -- Filtro ligado.
        enable : std_logic;
        -- Casa privilégio, causa e tipo de trap.
        match_privilege : std_logic;
        match_cause     : std_logic;
        match_interrupt : std_logic;
        -- Usa os comparadores, e qual deles em cada posição.
        match_first  : std_logic;
        first_select : std_logic;
        match_second  : std_logic;
        second_select : std_logic;
        -- Privilégios aceitos, um bit por valor.
        privileges : std_logic_vector(7 downto 0);
        -- Trap aceito: interrupção ('1') ou exceção ('0').
        interrupt : std_logic;
        -- Causas aceitas, um bit por valor.
        causes : word_st;
    end record te_filter_t;

    -- Filtro desligado.
    constant TE_FILTER_NONE : te_filter_t := (
        enable          => '0',
        match_privilege => '0',
        match_cause     => '0',
        match_interrupt => '0',
        match_first     => '0',
        first_select    => '0',
        match_second    => '0',
        second_select   => '0',
        privileges      => (others => '0'),
        interrupt       => '0',
        causes          => (others => '0')
    );

    -- Configuração vinda dos registradores.
    type te_config_t is record
        -- Componente ativo e codificador habilitado.
        active : std_logic;
        enable : std_logic;
        -- Trace de instruções ligado.
        tracing : std_logic;
        -- trTeInstMode: 0 desligado, 3 desvios (BTM) e 6 histórico (HTM e E-Trace).
        inst_mode : std_logic_vector(2 downto 0);
        -- Gatilhos ligam e desligam o trace.
        triggers : std_logic;
        -- Parar o hart em vez de perder trace.
        stall : std_logic;
        -- Omitir o identificador da fonte.
        inhibit_source : std_logic;
        -- Informar o contexto e o privilégio (Ownership da N-Trace).
        ownership : std_logic;
        -- Largura do identificador da fonte é 8 bits, e o identificador.
        source_on : std_logic;
        source    : std_logic_vector(7 downto 0);
        -- Mecanismo e intervalo da sincronização periódica.
        sync_mode : std_logic_vector(1 downto 0);
        sync_max  : std_logic_vector(3 downto 0);
        -- Modos opcionais da E-Trace.
        modes : te_modes_t;
        -- Histórico repetido, todos os saltos e bits altos do endereço (N-Trace).
        repeated_history : std_logic;
        all_jumps        : std_logic;
        extend_address   : std_logic;
        -- Trace de dados ligado, sem valores, sem endereços e a compressão do endereço.
        data_tracing  : std_logic;
        data_no_value : std_logic;
        data_no_addr  : std_logic;
        data_compress : std_logic_vector(1 downto 0);
        -- Parar o hart em vez de perder dados.
        data_stall : std_logic;
        -- O filtro 0 qualifica o trace de instruções e o de dados.
        inst_filter : std_logic;
        data_filter : std_logic;
        -- O filtro 0 e os comparadores.
        filter      : te_filter_t;
        comparators : te_comparators_t;
        -- O carimbo de tempo vai nos pacotes.
        time_enable : std_logic;
    end record te_config_t;

end package trace_encoder_pkg;
