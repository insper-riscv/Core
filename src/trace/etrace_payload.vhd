-- =============================================================================
-- Carga dos pacotes de instrução da E-Trace 2.1 (etrace_payload)
--
-- Monta, de forma combinacional, os bits do te_inst que o algoritmo pediu, o primeiro campo no bit 0, e estende o
-- último bit até o fim do vetor, para a compressão por sinal. Os formatos são os do capítulo 7 da especificação,
-- com irets da extensão de retorno implícito e o pacote de apoio padrão. Com DBG_TRACE_DATA, o campo type do
-- envelope, em '0', vem antes do pacote.
--
-- Cada formato é uma concatenação de larguras fixas; só o mapa de desvios muda de largura, num case.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.utils_pkg.all;
use work.pipeline_types.all;
use work.rhti_pkg.all;
use work.etrace_pkg.all;

entity etrace_payload is
    port (
        -- Pedido de pacote.
        i_request   : in    te_request_t;
        -- Modos em execução, informados no pacote de apoio.
        i_modes     : in    te_modes_t;
        -- A sincronização periódica está desligada.
        i_resync_off : in    std_logic;
        -- Modos do trace de dados: 0 ligado, 1 sem endereços, 2 sem valores, 3 endereços inteiros, 4 valores inteiros.
        i_data_mode : in    std_logic_vector(4 downto 0);
        -- Carga do pacote, com o sinal estendido.
        o_payload   : out   te_payload_st
    );
end entity etrace_payload;

architecture rtl of etrace_payload is

    -- Bits do carimbo de tempo nos formatos 3.
    constant TIME_W : natural := DBG_TRACE_TIME_BITS;
    -- Bits do contexto nos formatos 3.
    constant CONTEXT_W : natural := DBG_TRACE_CONTEXT_BITS;
    -- Bits do campo irets: só existe quando o hardware tem retorno implícito.
    constant IRETS_W : natural := pick(DBG_TRACE_RETURN_MODE = NONE, 0, TE_IRETS_BITS);
    -- Bits do subformato do formato 0: só existe com as duas extensões.
    constant F0S_W : natural := pick(DBG_TRACE_BPRED_BITS > 0 and DBG_TRACE_JTC_BITS > 0, 1, 0);
    -- Bits do índice do cache de destinos.
    constant CACHE_W : natural := DBG_TRACE_JTC_BITS;
    -- Expoente da pilha de retorno.
    constant STACK_EXP : natural := pick(DBG_TRACE_RETURN_MODE = PARTIAL or DBG_TRACE_RETURN_MODE = FULL,
                                         DBG_TRACE_RETURN_STACK, 0);
    -- Expoente do contador de chamadas.
    constant COUNTER_EXP : natural := pick(DBG_TRACE_RETURN_MODE = COUNTER, DBG_TRACE_RETURN_STACK, 0);

    -- Estende o bit mais alto do pacote até o fim da carga.
    function extend (
        packet : std_logic_vector
    ) return te_payload_st is
    begin

        return std_logic_vector(resize(signed(packet), TE_PAYLOAD_BITS));

    end function extend;

    -- Pacote sem o campo type.
    signal packet : te_payload_st;

begin

    proc_payload : process (all) is

        -- Endereço, notify, updiscon, irreport e irets dos formatos 0 a 2.
        variable tail : std_logic_vector(TE_ADDR_WIDTH + 2 + IRETS_W downto 0);
        -- Valores dos bits encadeados: cada um repete o anterior quando a condição não vale.
        variable notify   : std_logic;
        -- Bit updiscon codificado.
        variable updiscon : std_logic;
        -- Bit irreport codificado.
        variable irreport : std_logic;
        -- irreport e irets do formato 0 de índice, que parte do último bit do mapa.
        variable index_tail : std_logic_vector(IRETS_W downto 0);
        -- Contexto, carimbo de tempo, privilégio e branch dos formatos 3, depois do subformato.
        variable header : std_logic_vector(CONTEXT_W + TIME_W + 2 downto 0);
        -- Largura do mapa conforme o número de desvios.
        variable branches : std_logic_vector(4 downto 0);
        -- Bit anterior ao irreport no formato 0 de índice.
        variable previous : std_logic;

    begin

        notify   := i_request.notify xor i_request.address(TE_ADDR_WIDTH - 1);
        updiscon := i_request.updiscon xor notify;
        irreport := i_request.irreport xor updiscon;

        tail(TE_ADDR_WIDTH - 1 downto 0) := i_request.address;
        tail(TE_ADDR_WIDTH)              := notify;
        tail(TE_ADDR_WIDTH + 1)          := updiscon;
        tail(TE_ADDR_WIDTH + 2)          := irreport;
        for i in 0 to IRETS_W - 1 loop
            tail(TE_ADDR_WIDTH + 3 + i) := updiscon;
            if i_request.irreport = '1' then
                tail(TE_ADDR_WIDTH + 3 + i) := i_request.irets(i);
            end if;
        end loop;

        header := i_request.context_id(CONTEXT_W - 1 downto 0) & i_request.timestamp(TIME_W - 1 downto 0) &
                  i_request.priv & i_request.branch;
        branches := std_logic_vector(to_unsigned(i_request.branches, 5));
        packet <= (others => '0');

        case i_request.kind is

            when TE_SYNC =>
                packet <= extend(i_request.address & header & "00" & "11");

            when TE_TRAP =>
                if i_request.interrupt = '1' then
                    if i_modes.implicit_exception = '1' and i_request.thaddr = '1' then
                        packet <= extend(i_request.thaddr & i_request.interrupt & i_request.cause & header & "01" &
                                         "11");
                    else
                        packet <= extend(i_request.address & i_request.thaddr & i_request.interrupt &
                                             i_request.cause & header & "01" & "11");
                    end if;
                elsif i_modes.implicit_exception = '1' and i_request.thaddr = '1' then
                    packet <= extend(i_request.tval & i_request.thaddr & i_request.interrupt & i_request.cause &
                                         header & "01" & "11");
                else
                    packet <= extend(i_request.tval & i_request.address & i_request.thaddr & i_request.interrupt &
                                         i_request.cause & header & "01" & "11");
                end if;

            when TE_ADDRESS | TE_BRANCHES =>
                if i_request.counted = '1' then
                    if i_request.kind = TE_BRANCHES then
                        packet <= extend("00" & i_request.count & (F0S_W - 1 downto 0 => '0') & "00");
                    else
                        packet <= extend(tail & i_request.count_format & i_request.count &
                                             (F0S_W - 1 downto 0 => '0') & "00");
                    end if;
                elsif i_request.cached = '1' then
                    previous := branches(4);
                    if i_request.branches > 15 then
                        previous := i_request.branch_map(30);
                    elsif i_request.branches > 7 then
                        previous := i_request.branch_map(14);
                    elsif i_request.branches > 3 then
                        previous := i_request.branch_map(6);
                    elsif i_request.branches > 1 then
                        previous := i_request.branch_map(2);
                    elsif i_request.branches = 1 then
                        previous := i_request.branch_map(0);
                    end if;
                    index_tail(0) := i_request.irreport xor previous;
                    for i in 0 to IRETS_W - 1 loop
                        index_tail(i + 1) := previous;
                        if i_request.irreport = '1' then
                            index_tail(i + 1) := i_request.irets(i);
                        end if;
                    end loop;

                    if i_request.branches = 0 then
                        packet <= extend(index_tail & branches & i_request.cache_index(CACHE_W - 1 downto 0) &
                                             (F0S_W - 1 downto 0 => '1') & "00");
                    elsif i_request.branches = 1 then
                        packet <= extend(index_tail & i_request.branch_map(0 downto 0) & branches &
                                             i_request.cache_index(CACHE_W - 1 downto 0) &
                                             (F0S_W - 1 downto 0 => '1') & "00");
                    elsif i_request.branches <= 3 then
                        packet <= extend(index_tail & i_request.branch_map(2 downto 0) & branches &
                                             i_request.cache_index(CACHE_W - 1 downto 0) &
                                             (F0S_W - 1 downto 0 => '1') & "00");
                    elsif i_request.branches <= 7 then
                        packet <= extend(index_tail & i_request.branch_map(6 downto 0) & branches &
                                             i_request.cache_index(CACHE_W - 1 downto 0) &
                                             (F0S_W - 1 downto 0 => '1') & "00");
                    elsif i_request.branches <= 15 then
                        packet <= extend(index_tail & i_request.branch_map(14 downto 0) & branches &
                                             i_request.cache_index(CACHE_W - 1 downto 0) &
                                             (F0S_W - 1 downto 0 => '1') & "00");
                    else
                        packet <= extend(index_tail & i_request.branch_map & branches &
                                             i_request.cache_index(CACHE_W - 1 downto 0) &
                                             (F0S_W - 1 downto 0 => '1') & "00");
                    end if;
                elsif i_request.kind = TE_BRANCHES then
                    -- Mapa cheio sem endereço: branches em zero.
                    packet <= extend(i_request.branch_map & "00000" & "01");
                elsif i_request.branches = 0 then
                    packet <= extend(tail & "10");
                elsif i_request.branches = 1 then
                    packet <= extend(tail & i_request.branch_map(0 downto 0) & branches & "01");
                elsif i_request.branches <= 3 then
                    packet <= extend(tail & i_request.branch_map(2 downto 0) & branches & "01");
                elsif i_request.branches <= 7 then
                    packet <= extend(tail & i_request.branch_map(6 downto 0) & branches & "01");
                elsif i_request.branches <= 15 then
                    packet <= extend(tail & i_request.branch_map(14 downto 0) & branches & "01");
                else
                    packet <= extend(tail & i_request.branch_map & branches & "01");
                end if;

            when TE_SUPPORT =>
                -- full_data, full_daddress, nodata, noaddr, mmacas_ext, dloss, denable, tamanhos, modos, qual_status,
                -- encoder_mode, ienable, subformato e formato.
                packet <= extend(i_data_mode(4 downto 1) & "1" & i_request.data_lost & i_data_mode(0) &
                                     std_logic_vector(to_unsigned(DBG_TRACE_JTC_BITS, 3)) &
                                     std_logic_vector(to_unsigned(DBG_TRACE_BPRED_BITS, 3)) &
                                     std_logic_vector(to_unsigned(COUNTER_EXP, 4)) &
                                     std_logic_vector(to_unsigned(STACK_EXP, 3)) &
                                     std_logic_vector(to_unsigned(F0S_W, 2)) &
                                     std_logic_vector(to_unsigned(TIME_W / 16, 3)) &
                                     to_sl(DBG_TRACE_RETURN_MODE /= NONE) & i_resync_off & i_modes.full_address &
                                     i_modes.implicit_exception & i_modes.jump_target_cache &
                                     i_modes.branch_prediction & i_modes.implicit_return & i_modes.sequential_jump &
                                     i_request.status & "00" & i_request.enabled & "11" & "11");

            when TE_NOTHING =>
                null;

        end case;

    end process proc_payload;

    gen_type : if DBG_TRACE_DATA generate
        o_payload <= packet(TE_PAYLOAD_BITS - 2 downto 0) & '0';
    else generate
        o_payload <= packet;
    end generate gen_type;

end architecture rtl;
