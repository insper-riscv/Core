-- =============================================================================
-- Tipos internos do codificador E-Trace (etrace_pkg)
--
-- O evento da RHTI como o codificador o guarda no pipeline de três posições, o pedido de pacote que o algoritmo
-- entrega ao montador da carga e a configuração que vem dos registradores de controle.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.utils_pkg.all;
use work.pipeline_types.all;
use work.rhti_pkg.all;

package etrace_pkg is

    -- Largura do endereço informado, sem os bits que o alinhamento das instruções zera.
    constant TE_ADDR_WIDTH : natural := XLEN - RHTI_IADDR_LSB;
    -- Desvios num mapa cheio.
    constant TE_MAP_BRANCHES : natural := 31;
    -- Bits do campo irets.
    constant TE_IRETS_BITS : natural := 8;
    -- Bits da carga de um pacote, com o campo type do envelope e a folga do sinal.
    constant TE_PAYLOAD_BITS : natural := 128 + DBG_TRACE_CONTEXT_BITS;
    -- Bytes da carga.
    constant TE_PAYLOAD_BYTES : natural := TE_PAYLOAD_BITS / 8;
    -- Bytes de um pacote no fluxo: cabeçalho, srcID e carga.
    constant TE_PACKET_BYTES : natural := TE_PAYLOAD_BYTES + 2;

    -- Carga de um pacote.
    subtype te_payload_st is std_logic_vector(TE_PAYLOAD_BITS - 1 downto 0);

    -- Um evento da RHTI numa posição do pipeline do algoritmo.
    type te_event_t is record
        -- A posição guarda um evento qualificado para o trace.
        valid : std_logic;
        -- Sinais do hart.
        rhti : rhti_instr_t;
        -- A sincronização periódica venceu antes deste evento: ele sai num formato 3.
        resync : std_logic;
    end record te_event_t;

    -- Posição vazia.
    constant TE_EVENT_NONE : te_event_t := (
        valid  => '0',
        rhti   => RHTI_INSTR_NONE,
        resync => '0'
    );

    -- O que o algoritmo pede para enviar.
    type te_kind_t is (
        TE_NOTHING,
        -- Formato 3, subformato 0.
        TE_SYNC,
        -- Formato 3, subformato 1.
        TE_TRAP,
        -- Formato 1 ou 2, ou formato 0, com endereço.
        TE_ADDRESS,
        -- Formato 1 sem endereço, ou formato 0 de contagem sem endereço.
        TE_BRANCHES,
        -- Formato 3, subformato 3.
        TE_SUPPORT
    );

    -- Pedido de pacote.
    type te_request_t is record
        -- Tipo do pedido.
        kind : te_kind_t;
        -- Campo branch dos formatos 3: '0' num desvio tomado.
        branch : std_logic;
        -- Privilégio.
        priv : rhti_priv_st;
        -- Carimbo de tempo.
        timestamp : rhti_time_st;
        -- Contexto que o hart informa.
        context_id : rhti_context_st;
        -- Pacote de apoio: houve perda de pacotes de dados (dloss).
        data_lost : std_logic;
        -- Causa do trap.
        cause : rhti_ecause_st;
        -- O trap é uma interrupção.
        interrupt : std_logic;
        -- O endereço é o do tratador.
        thaddr : std_logic;
        -- Valor do trap.
        tval : word_st;
        -- Endereço inteiro ou a diferença, já sem os bits de alinhamento.
        address : std_logic_vector(TE_ADDR_WIDTH - 1 downto 0);
        -- Desvios do mapa, de 0 a 31.
        branches : natural range 0 to TE_MAP_BRANCHES;
        -- Mapa de desvios, o mais antigo no bit 0 e '1' para não tomado.
        branch_map : std_logic_vector(TE_MAP_BRANCHES - 1 downto 0);
        -- O endereço foi pedido por um gatilho.
        notify : std_logic;
        -- Um formato 3 vem depois do alvo de um salto não inferível.
        updiscon : std_logic;
        -- irets vale.
        irreport : std_logic;
        -- Retornos implícitos desde o último desvio ou pacote.
        irets : std_logic_vector(TE_IRETS_BITS - 1 downto 0);
        -- O pacote leva a contagem do preditor (formato 0, subformato 0).
        counted : std_logic;
        -- Acertos do preditor menos 31.
        count : std_logic_vector(31 downto 0);
        -- branch_fmt do formato 0.
        count_format : std_logic_vector(1 downto 0);
        -- O endereço está no cache de destinos (formato 0, subformato 1).
        cached : std_logic;
        -- Índice no cache de destinos, nos bits baixos.
        cache_index : std_logic_vector(6 downto 0);
        -- qual_status do pacote de apoio.
        status : std_logic_vector(1 downto 0);
        -- O trace de instruções está ligado (pacote de apoio).
        enabled : std_logic;
    end record te_request_t;

    -- Pedido vazio.
    constant TE_REQUEST_NONE : te_request_t := (
        kind         => TE_NOTHING,
        branch       => '1',
        priv         => RHTI_PRIV_MACHINE,
        timestamp    => (others => '0'),
        context_id   => (others => '0'),
        data_lost    => '0',
        cause        => (others => '0'),
        interrupt    => '0',
        thaddr       => '0',
        tval         => (others => '0'),
        address      => (others => '0'),
        branches     => 0,
        branch_map   => (others => '0'),
        notify       => '0',
        updiscon     => '0',
        irreport     => '0',
        irets        => (others => '0'),
        counted      => '0',
        count        => (others => '0'),
        count_format => "00",
        cached       => '0',
        cache_index  => (others => '0'),
        status       => "00",
        enabled      => '0'
    );

    -- qual_status: sem mudança.
    constant TE_QUAL_NO_CHANGE : std_logic_vector(1 downto 0) := "00";
    -- qual_status: o trace acabou e o último pacote só saiu por isso.
    constant TE_QUAL_ENDED_REPORTED : std_logic_vector(1 downto 0) := "01";
    -- qual_status: pacotes perdidos.
    constant TE_QUAL_LOST : std_logic_vector(1 downto 0) := "10";
    -- qual_status: o trace acabou e o último pacote sairia de qualquer modo.
    constant TE_QUAL_ENDED_NOT_REPORTED : std_logic_vector(1 downto 0) := "11";

    -- Modos em execução, dos registradores de controle.
    type te_modes_t is record
        -- Endereços sempre inteiros.
        full_address : std_logic;
        -- Exceção implícita.
        implicit_exception : std_logic;
        -- Salto inferível em sequência.
        sequential_jump : std_logic;
        -- Retorno implícito.
        implicit_return : std_logic;
        -- Preditor de desvios.
        branch_prediction : std_logic;
        -- Cache de destinos.
        jump_target_cache : std_logic;
    end record te_modes_t;

    -- Todos os modos opcionais desligados.
    constant TE_MODES_NONE : te_modes_t := (others => '0');

    -- Bits de endereço das entradas do cache de destinos.
    constant TE_CACHE_BITS : natural := pick(DBG_TRACE_JTC_BITS = 0, 1, DBG_TRACE_JTC_BITS);
    -- Bits de endereço das entradas do preditor de desvios.
    constant TE_PREDICTOR_BITS : natural := pick(DBG_TRACE_BPRED_BITS = 0, 1, DBG_TRACE_BPRED_BITS);

end package etrace_pkg;
