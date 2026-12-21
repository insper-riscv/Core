-- =============================================================================
-- Algoritmo de compressão da E-Trace 2.1 (etrace_control)
--
-- É o algoritmo de referência da especificação (capítulo 9) para um hart que retira uma instrução por ciclo. Os eventos
-- da RHTI passam por três posições (anterior, atual e próximo); o pacote do evento atual é decidido no ciclo seguinte
-- ao que o traz para essa posição, quando o próximo já é conhecido. Um evento é uma retirada ou um trap.
--
-- O estado que o decodificador repete (mapa de desvios, preditor, pilha de retorno, cache de destinos e último
-- endereço) muda só ao processar o evento atual, na ordem em que o decodificador o percorre. Quatro regras
-- conservadoras mantêm os dois lados iguais:
--   1. A ressincronização não cai no alvo de um retorno mal previsto, porque o formato 3 não leva irets.
--   2. O destino de um retorno implícito invalida a entrada dele no cache, em vez de ser guardado.
--   3. Todo formato 3 de início ou de trap invalida o cache inteiro.
--   4. A entrada que o pacote anterior guardou não é informada pelo índice: o decodificador consulta o cache antes de
--      percorrer o que ficou pendente desse pacote.
--
-- Quando o trace para (ligação ou qualificação), o pipeline esvazia e o último evento é informado, com o_stopped
-- para o pacote de apoio.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.utils_pkg.all;
use work.pipeline_types.all;
use work.rhti_pkg.all;
use work.etrace_pkg.all;

entity etrace_control is
    port (
        -- Sinal de clock.
        i_clk       : in    std_logic;
        -- Reset ativo em '1', síncrono.
        i_rst       : in    std_logic;
        -- Descarta o estado, depois de uma perda de pacotes ou com o componente desligado.
        i_abort     : in    std_logic;
        -- Evento da RHTI, com o carimbo de tempo que os pacotes levam.
        i_rhti      : in    rhti_instr_t;
        -- O evento entra no trace: trace ligado, filtros satisfeitos e hart sem inibir.
        i_qualified : in    std_logic;
        -- O trace está parado: o pipeline esvazia sem esperar outro evento.
        i_stopping  : in    std_logic;
        -- Modos opcionais ligados.
        i_modes     : in    te_modes_t;
        -- Mecanismo de sincronização periódica: desligada, pacotes, ciclos ou meias-palavras.
        i_sync_mode : in    std_logic_vector(1 downto 0);
        -- Intervalo de sincronização, 2**(valor + 4).
        i_sync_max  : in    std_logic_vector(3 downto 0);
        -- Pedido de pacote, em TE_REQUEST_NONE nos ciclos sem pacote.
        o_request   : out   te_request_t;
        -- Não há evento qualificado a processar.
        o_empty     : out   std_logic;
        -- Pulso: o último evento qualificado foi processado.
        o_stopped   : out   std_logic;
        -- qual_status do fim, junto de o_stopped.
        o_status    : out   std_logic_vector(1 downto 0)
    );
end entity etrace_control;

architecture rtl of etrace_control is

    -- Bits do contador de sincronização, até 2**19.
    constant SYNC_BITS : natural := 20;
    -- Retornos sem informar que obrigam um pacote.
    constant IRETS_MAX : natural := 255;
    -- Bits guardados na pilha: os 16 baixos no modo parcial.
    constant ENTRY_BITS : natural := pick(DBG_TRACE_RETURN_MODE = PARTIAL, 16, TE_ADDR_WIDTH);
    -- Há hardware de retorno implícito.
    constant HAS_RETURN : boolean := DBG_TRACE_RETURN_MODE /= NONE;

    -- Posições do algoritmo.
    signal prev_q : te_event_t := TE_EVENT_NONE;
    -- Sinal curr_q do grupo acima.
    signal curr_q : te_event_t := TE_EVENT_NONE;
    -- Sinal next_q do grupo acima.
    signal next_q : te_event_t := TE_EVENT_NONE;
    -- O evento atual chegou no ciclo anterior e é processado neste.
    signal process_q : std_logic := '0';
    -- Há um evento novo, e há um deslocamento do pipeline.
    signal arriving : std_logic;
    -- O pipeline do algoritmo anda neste ciclo.
    signal shift    : std_logic;

    -- Mapa de desvios não informados, o mais antigo no bit 0 e '1' para não tomado.
    signal map_q : std_logic_vector(TE_MAP_BRANCHES - 1 downto 0) := (others => '0');
    -- Desvios no mapa.
    signal branches_q : natural range 0 to TE_MAP_BRANCHES := 0;
    -- Todos os desvios do mapa foram previstos.
    signal all_hit_q : std_logic := '1';
    -- O preditor está só contando acertos.
    signal counting_q : std_logic := '0';
    -- Acertos contados.
    signal hits_q : unsigned(31 downto 0) := (others => '0');
    -- Retornos implícitos desde o último desvio ou pacote.
    signal irets_q : natural range 0 to IRETS_MAX := 0;
    -- Destino previsto do retorno processado por último.
    signal target_q : std_logic_vector(TE_ADDR_WIDTH - 1 downto 0) := (others => '0');
    -- Há um destino previsto.
    signal target_valid_q : std_logic := '0';
    -- O evento processado por último retirou uma instrução.
    signal prev_retired_q : std_logic := '0';
    -- O salto processado por último é inferível em sequência.
    signal sequential_q : std_logic := '0';
    -- A exceção anterior já saiu num formato 3 com thaddr em zero.
    signal trap_reported_q : std_logic := '0';
    -- Último endereço informado, sem os bits de alinhamento.
    signal last_address_q : std_logic_vector(TE_ADDR_WIDTH - 1 downto 0) := (others => '0');
    -- Contador de sincronização e marca de que um evento já a carrega.
    signal sync_count_q : unsigned(SYNC_BITS - 1 downto 0) := (others => '0');
    -- Um evento já leva a marca de sincronização.
    signal sync_armed_q : std_logic := '0';

    -- Pacote decidido neste ciclo.
    signal request : te_request_t;
    -- Retornos implícitos depois do evento atual, se nenhum pacote sair.
    signal irets_next : natural range 0 to IRETS_MAX;
    -- O evento atual é um trap.
    signal curr_trap : boolean;
    -- O evento atual é um desvio condicional.
    signal curr_branch : boolean;
    -- O desvio atual foi tomado.
    signal curr_taken : std_logic;
    -- Endereço atual sem os bits de alinhamento.
    signal curr_address : std_logic_vector(TE_ADDR_WIDTH - 1 downto 0);
    -- O evento anterior é uma descontinuidade que o binário não dá.
    signal prev_updiscon : boolean;
    -- O retorno anterior não foi ao destino previsto.
    signal mispredicted : boolean;
    -- O atual é um retorno previsto que o próximo não seguiu.
    signal curr_mispredicts : boolean;
    -- O atual é a primeira de um trecho, por formato 3.
    signal synchronizes : boolean;
    -- O formato 3 esvazia o estado repetido.
    signal clean : boolean;

    -- Pilha de retorno.
    signal stack_clear : std_logic;
    -- Empilha o endereço de retorno.
    signal stack_push  : std_logic;
    -- Desempilha o topo.
    signal stack_pop   : std_logic;
    -- A pilha não está vazia.
    signal stack_valid : std_logic;
    -- Topo da pilha.
    signal stack_top   : std_logic_vector(ENTRY_BITS - 1 downto 0);
    -- Endereço de retorno da chamada atual.
    signal link        : std_logic_vector(ENTRY_BITS - 1 downto 0);
    -- Preditor de desvios.
    signal predict : std_logic;
    -- Atualiza o preditor com o desvio atual.
    signal update  : std_logic;
    -- Cache de destinos.
    signal cache_hit        : std_logic;
    -- Guarda o destino atual no cache.
    signal cache_store      : std_logic;
    -- Invalida a entrada do destino atual.
    signal cache_invalidate : std_logic;
    -- Índice guardado pelo pacote anterior, que ainda não pode ser informado.
    signal stored_index_q : std_logic_vector(TE_CACHE_BITS - 1 downto 0) := (others => '0');
    -- O pacote anterior guardou uma entrada.
    signal stored_q       : std_logic := '0';
    -- O cache acerta uma entrada que o decodificador já tem.
    signal cache_usable : std_logic;

    -- Diz se o evento é uma exceção ou uma interrupção.
    function is_trap (
        event : te_event_t
    ) return boolean is
    begin

        return event.valid = '1' and event.rhti.iretire = '0';

    end function is_trap;

    -- Diz se o destino do salto não sai do binário.
    function is_uninferable (
        itype : rhti_itype_st
    ) return boolean is
    begin

        return itype = RHTI_ITYPE_TRAP_RETURN or itype = RHTI_ITYPE_UNINFERABLE_CALL or
               itype = RHTI_ITYPE_UNINFERABLE_JUMP or itype = RHTI_ITYPE_COROUTINE_SWAP or
               itype = RHTI_ITYPE_RETURN or itype = RHTI_ITYPE_OTHER_UNINFERABLE_JUMP;

    end function is_uninferable;

begin

    arriving <= i_qualified and (i_rhti.iretire or
                    to_sl(i_rhti.itype = RHTI_ITYPE_EXCEPTION or i_rhti.itype = RHTI_ITYPE_INTERRUPT));
    -- Parado, o pipeline desloca posições vazias até o último evento sair; um evento desqualificado faz o mesmo.
    shift <= arriving or ((i_stopping or (i_rhti.iretire and not i_qualified)) and (curr_q.valid or next_q.valid));

    proc_pipe : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_abort = '1' then
                prev_q       <= TE_EVENT_NONE;
                curr_q       <= TE_EVENT_NONE;
                next_q       <= TE_EVENT_NONE;
                process_q    <= '0';
                sync_armed_q <= '0';
            else
                process_q <= shift and next_q.valid;
                if shift = '1' then
                    prev_q <= curr_q;
                    curr_q <= next_q;
                    next_q <= TE_EVENT_NONE;
                    if arriving = '1' then
                        next_q.valid <= '1';
                        next_q.rhti  <= i_rhti;
                        if i_sync_mode /= "00" and sync_armed_q = '0' and
                           sync_count_q >= shift_left(to_unsigned(16, SYNC_BITS), to_integer(unsigned(i_sync_max))) then
                            next_q.resync <= '1';
                            sync_armed_q  <= '1';
                        end if;
                    end if;
                end if;
                -- Um formato 3 ou uma ressincronização adiada liberam a próxima marca.
                if (process_q = '1' and synchronizes) or
                   (process_q = '1' and next_q.resync = '1' and curr_mispredicts) then
                    sync_armed_q <= '0';
                end if;
            end if;
        end if;

    end process proc_pipe;

    curr_trap    <= is_trap(curr_q);
    curr_branch  <= curr_q.rhti.iretire = '1' and (curr_q.rhti.itype = RHTI_ITYPE_TAKEN_BRANCH or
                                                    curr_q.rhti.itype = RHTI_ITYPE_NOT_TAKEN_BRANCH);
    curr_taken   <= to_sl(curr_q.rhti.itype = RHTI_ITYPE_TAKEN_BRANCH);
    curr_address <= curr_q.rhti.iaddr(XLEN - 1 downto RHTI_IADDR_LSB);

    -- Só com contador não há endereço a comparar, e todo retorno inferido vale: o modo supõe um programa bem
    -- comportado.
    mispredicted <= HAS_RETURN and DBG_TRACE_RETURN_MODE /= COUNTER and i_modes.implicit_return = '1' and
                    prev_q.rhti.itype = RHTI_ITYPE_RETURN and target_valid_q = '1' and
                    curr_address(ENTRY_BITS - 1 downto 0) /= target_q(ENTRY_BITS - 1 downto 0);

    prev_updiscon <= prev_q.valid = '1' and prev_q.rhti.iretire = '1' and is_uninferable(prev_q.rhti.itype) and
                     not (sequential_q = '1') and
                     not (HAS_RETURN and i_modes.implicit_return = '1' and prev_q.rhti.itype = RHTI_ITYPE_RETURN and
                          target_valid_q = '1' and not mispredicted);

    curr_mispredicts <= HAS_RETURN and i_modes.implicit_return = '1' and curr_q.rhti.itype = RHTI_ITYPE_RETURN and
                        stack_valid = '1' and next_q.valid = '1' and DBG_TRACE_RETURN_MODE /= COUNTER and
                        next_q.rhti.iaddr(ENTRY_BITS + RHTI_IADDR_LSB - 1 downto RHTI_IADDR_LSB) /= stack_top;

    synchronizes <= curr_q.valid = '1' and not curr_trap and
                    (is_trap(prev_q) or prev_q.valid = '0' or curr_q.rhti.priv /= prev_q.rhti.priv or
                     curr_q.resync = '1');
    clean        <= synchronizes and (prev_q.valid = '0' or i_sync_mode /= "00" or is_trap(prev_q));

    -- -------------------------------------------------------------------------
    -- Escolha do pacote
    -- -------------------------------------------------------------------------
    proc_request : process (all) is

        -- Pedido em montagem.
        variable pkt : te_request_t;
        -- Desvios e acertos depois do evento atual.
        variable branches : natural range 0 to TE_MAP_BRANCHES;
        -- Mapa de desvios em montagem.
        variable branch_bits : std_logic_vector(TE_MAP_BRANCHES - 1 downto 0);
        -- O preditor está contando.
        variable counting : boolean;
        -- Acertos contados.
        variable hits : unsigned(31 downto 0);
        -- O preditor errou o desvio atual enquanto contava.
        variable failed : boolean;
        -- Há desvios que o próximo formato 3 não informa.
        variable pending : boolean;
        -- Retornos antes e depois do evento atual.
        variable irets_before : natural range 0 to IRETS_MAX;
        -- Retornos depois do evento atual.
        variable irets_after : natural range 0 to IRETS_MAX;
        -- O pacote leva um endereço.
        variable report_address : boolean;
        -- O próximo evento sai num formato 3.
        variable next_syncs : boolean;
        -- Endereço atual em diferença ou inteiro.
        variable delta : std_logic_vector(TE_ADDR_WIDTH - 1 downto 0);
        -- Trap que o pacote informa.
        variable source : rhti_instr_t;

    begin

        pkt          := TE_REQUEST_NONE;
        branches     := branches_q;
        branch_bits  := map_q;
        counting     := counting_q = '1';
        hits         := hits_q;
        failed       := false;
        report_address := false;
        stack_clear  <= '0';
        stack_push   <= '0';
        stack_pop    <= '0';
        update       <= '0';
        cache_store  <= '0';
        cache_invalidate <= '0';

        irets_before := irets_q;
        if prev_q.rhti.iretire = '1' and (prev_q.rhti.itype = RHTI_ITYPE_TAKEN_BRANCH or
                                          prev_q.rhti.itype = RHTI_ITYPE_NOT_TAKEN_BRANCH) then
            irets_before := 0;
        end if;
        irets_after := irets_before;

        if process_q = '1' and curr_q.valid = '1' then
            -- Retorno implícito: a chegada na instrução empilha ou desempilha.
            if HAS_RETURN and not curr_trap then
                if clean then
                    stack_clear <= '1';
                end if;
                if curr_q.rhti.itype = RHTI_ITYPE_UNINFERABLE_CALL or
                   curr_q.rhti.itype = RHTI_ITYPE_INFERABLE_CALL then
                    stack_push <= '1';
                elsif curr_q.rhti.itype = RHTI_ITYPE_RETURN and not clean and stack_valid = '1' then
                    stack_pop <= '1';
                    if irets_after /= IRETS_MAX then
                        irets_after := irets_after + 1;
                    end if;
                end if;
            end if;

            -- Desvio condicional: entra no mapa, salvo o que vai no campo branch de um formato 3.
            if curr_branch then
                update <= to_sl(DBG_TRACE_BPRED_BITS > 0);
                if not synchronizes then
                    if counting then
                        if predict = curr_taken then
                            hits := hits + 1;
                        else
                            failed := true;
                        end if;
                    else
                        branch_bits(branches) := not curr_taken;
                        branches              := branches + 1;
                    end if;
                end if;
            end if;

            pkt.priv      := curr_q.rhti.priv;
            pkt.timestamp := curr_q.rhti.timestamp;
            pkt.context_id := curr_q.rhti.ctx;
            pkt.branch    := not (curr_taken and to_sl(curr_branch));
            next_syncs    := next_q.valid = '1' and
                             (next_q.rhti.priv /= curr_q.rhti.priv or
                              (next_q.resync = '1' and not curr_mispredicts));
            pending       := branches /= 0 or counting or irets_after /= 0;
            source        := curr_q.rhti;

            if curr_trap then
                if is_trap(prev_q) then
                    pkt.kind := TE_TRAP;
                    source   := prev_q.rhti;
                elsif prev_q.valid = '0' or prev_updiscon or next_q.valid = '0' then
                    pkt.kind := TE_TRAP;
                end if;
            elsif is_trap(prev_q) then
                if trap_reported_q = '1' then
                    pkt.kind := TE_SYNC;
                else
                    pkt.kind   := TE_TRAP;
                    pkt.thaddr := '1';
                    source     := prev_q.rhti;
                end if;
            elsif synchronizes then
                pkt.kind := TE_SYNC;
            elsif prev_updiscon or curr_q.rhti.trigger(RHTI_TRIGGER_NOTIFY_BIT) = '1' or is_trap(next_q) or
                  next_q.valid = '0' or (next_syncs and pending) or irets_after = IRETS_MAX or
                  (counting and hits = x"FFFFFFFF") then
                pkt.kind       := TE_ADDRESS;
                report_address := true;
            elsif failed or
                  (branches = TE_MAP_BRANCHES and not (i_modes.branch_prediction = '1' and all_hit_q = '1' and
                                                       (not curr_branch or predict = curr_taken))) then
                pkt.kind := TE_BRANCHES;
            end if;

            pkt.cause     := source.cause;
            pkt.tval      := source.tval;
            pkt.interrupt := to_sl(source.itype = RHTI_ITYPE_INTERRUPT);

            -- Endereço: inteiro nos formatos 3, inteiro ou em diferença nos demais.
            delta := std_logic_vector(unsigned(curr_address) - unsigned(last_address_q));
            if pkt.kind = TE_SYNC or pkt.kind = TE_TRAP or i_modes.full_address = '1' then
                pkt.address := curr_address;
            else
                pkt.address := delta;
            end if;

            -- Mapa ou contagem do preditor.
            if pkt.kind = TE_ADDRESS or pkt.kind = TE_BRANCHES then
                pkt.branches   := branches;
                pkt.branch_map := branch_bits;
                if counting then
                    pkt.counted := '1';
                    pkt.count   := std_logic_vector(hits - TE_MAP_BRANCHES);
                    if report_address then
                        pkt.count_format := "1" & to_sl(failed);
                    end if;
                end if;
            end if;

            if report_address then
                pkt.notify   := curr_q.rhti.trigger(RHTI_TRIGGER_NOTIFY_BIT);
                pkt.updiscon := to_sl(prev_updiscon and (is_trap(next_q) or next_syncs));
                if HAS_RETURN and i_modes.implicit_return = '1' then
                    if mispredicted then
                        pkt.irreport := '1';
                        if irets_before /= 0 then
                            pkt.irets := std_logic_vector(to_unsigned(irets_before - 1, TE_IRETS_BITS));
                        end if;
                    elsif irets_after /= 0 and not prev_updiscon then
                        -- O alvo de um salto não inferível, inclusive um retorno com a pilha vazia, não leva irets:
                        -- o decodificador pararia no mesmo endereço alcançado por um retorno implícito anterior.
                        pkt.irreport := '1';
                        pkt.irets    := std_logic_vector(to_unsigned(irets_after, TE_IRETS_BITS));
                    end if;
                end if;

                -- Cache de destinos: o alvo de uma descontinuidade é guardado ou informado pelo índice.
                if DBG_TRACE_JTC_BITS > 0 and i_modes.jump_target_cache = '1' then
                    if prev_updiscon then
                        if cache_usable = '1' and not counting then
                            pkt.cached := '1';
                        else
                            cache_store <= '1';
                        end if;
                    elsif prev_q.rhti.itype = RHTI_ITYPE_RETURN and target_valid_q = '1' then
                        cache_invalidate <= '1';
                    end if;
                    pkt.cache_index(TE_CACHE_BITS - 1 downto 0) := curr_address(TE_CACHE_BITS - 1 downto 0);
                end if;
            elsif DBG_TRACE_JTC_BITS > 0 and prev_q.rhti.itype = RHTI_ITYPE_RETURN and target_valid_q = '1' and
                  not mispredicted then
                cache_invalidate <= '1';
            end if;
        end if;

        request    <= pkt;
        irets_next <= irets_after;

    end process proc_request;

    o_request    <= request;
    cache_usable <= cache_hit when stored_q = '0' or stored_index_q /= curr_address(TE_CACHE_BITS - 1 downto 0) else
                    '0';

    proc_stored : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_abort = '1' then
                stored_q <= '0';
            elsif request.kind /= TE_NOTHING then
                stored_q       <= cache_store;
                stored_index_q <= curr_address(TE_CACHE_BITS - 1 downto 0);
            end if;
        end if;

    end process proc_stored;

    -- -------------------------------------------------------------------------
    -- Estado repetido pelo decodificador
    -- -------------------------------------------------------------------------
    proc_state : process (i_clk) is

        -- Desvios e acertos depois do evento atual.
        variable branches : natural range 0 to TE_MAP_BRANCHES;
        -- Mapa de desvios em montagem.
        variable branch_bits : std_logic_vector(TE_MAP_BRANCHES - 1 downto 0);
        -- Todos os desvios foram previstos.
        variable all_hit : std_logic;

    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_abort = '1' then
                branches_q      <= 0;
                map_q           <= (others => '0');
                counting_q      <= '0';
                all_hit_q       <= '1';
                irets_q         <= 0;
                target_valid_q  <= '0';
                prev_retired_q  <= '0';
                sequential_q    <= '0';
                trap_reported_q <= '0';
                sync_count_q    <= (others => '0');
            else
                if i_sync_mode = "10" and curr_q.valid = '1' then
                    sync_count_q <= sync_count_q + 1;
                elsif i_sync_mode = "11" and i_rhti.iretire = '1' and i_qualified = '1' then
                    sync_count_q <= sync_count_q + 1 + unsigned'(0 => i_rhti.ilastsize);
                elsif i_sync_mode = "01" and request.kind /= TE_NOTHING then
                    sync_count_q <= sync_count_q + 1;
                end if;

                if process_q = '1' and curr_q.valid = '1' then
                    branches    := branches_q;
                    branch_bits := map_q;
                    all_hit     := all_hit_q;

                    if curr_branch and not synchronizes then
                        if counting_q = '1' then
                            if predict = curr_taken then
                                hits_q <= hits_q + 1;
                            end if;
                        else
                            branch_bits(branches) := not curr_taken;
                            branches              := branches + 1;
                            all_hit               := all_hit and to_sl(predict = curr_taken);
                        end if;
                    end if;

                    if request.kind /= TE_NOTHING then
                        -- Todo pacote leva os desvios pendentes ou os zera.
                        branches    := 0;
                        branch_bits := (others => '0');
                        counting_q  <= '0';
                        all_hit     := '1';
                    elsif branches = TE_MAP_BRANCHES and i_modes.branch_prediction = '1' and all_hit = '1' then
                        counting_q <= '1';
                        hits_q      <= to_unsigned(TE_MAP_BRANCHES, hits_q'length);
                        branches    := 0;
                        branch_bits := (others => '0');
                    end if;
                    branches_q <= branches;
                    map_q      <= branch_bits;
                    all_hit_q  <= all_hit;

                    irets_q <= irets_next;
                    if request.kind /= TE_NOTHING then
                        irets_q <= 0;
                    end if;

                    if curr_q.rhti.iretire = '1' then
                        target_valid_q <= stack_pop;
                        target_q       <= std_logic_vector(resize(unsigned(stack_top), TE_ADDR_WIDTH));
                        sequential_q   <= curr_q.rhti.sijump and i_modes.sequential_jump and prev_retired_q and
                                          not to_sl(synchronizes);
                    end if;
                    prev_retired_q <= curr_q.rhti.iretire;

                    if curr_trap then
                        trap_reported_q <= to_sl(request.kind = TE_TRAP and not is_trap(prev_q));
                    elsif not is_trap(prev_q) then
                        trap_reported_q <= '0';
                    end if;

                    if request.kind = TE_SYNC or (request.kind = TE_TRAP and request.thaddr = '1') then
                        sync_count_q <= (others => '0');
                    end if;
                    if request.kind = TE_SYNC or request.kind = TE_ADDRESS or
                       (request.kind = TE_TRAP and request.thaddr = '1') then
                        last_address_q <= curr_address;
                    end if;
                end if;
            end if;
        end if;

    end process proc_state;

    o_empty   <= not (curr_q.valid or next_q.valid);
    o_stopped <= process_q and curr_q.valid and not next_q.valid;
    o_status  <= TE_QUAL_ENDED_NOT_REPORTED when request.kind = TE_ADDRESS and prev_updiscon else
                 TE_QUAL_ENDED_REPORTED;

    gen_stack : if HAS_RETURN generate

        -- Endereço de retorno da chamada: a instrução seguinte, em unidades do alinhamento.
        link <= std_logic_vector(resize(unsigned(curr_address) + 2, ENTRY_BITS))
                when RHTI_IADDR_LSB = 1 and curr_q.rhti.ilastsize = '1' else
                std_logic_vector(resize(unsigned(curr_address) + 1, ENTRY_BITS));

        inst_return_stack : entity work.trace_return_stack
            generic map (
                depth_bits => pick(DBG_TRACE_RETURN_STACK = 0, 1, DBG_TRACE_RETURN_STACK),
                entry_bits => ENTRY_BITS,
                count_only => DBG_TRACE_RETURN_MODE = COUNTER
            )
            port map (
                i_clk     => i_clk,
                i_clear   => stack_clear,
                i_push    => stack_push,
                i_pop     => stack_pop,
                i_address => link,
                o_valid   => stack_valid,
                o_top     => stack_top
            );

    else generate
        stack_valid <= '0';
        stack_top   <= (others => '0');
    end generate gen_stack;

    gen_predictor : if DBG_TRACE_BPRED_BITS > 0 generate

        inst_predictor : entity work.trace_branch_predictor
            generic map (
                index_bits => TE_PREDICTOR_BITS
            )
            port map (
                i_clk     => i_clk,
                i_clear   => to_sl(process_q = '1' and clean),
                i_update  => update,
                i_index   => curr_address(TE_PREDICTOR_BITS - 1 downto 0),
                i_taken   => curr_taken,
                o_predict => predict
            );

    else generate
        predict <= '0';
    end generate gen_predictor;

    gen_cache : if DBG_TRACE_JTC_BITS > 0 generate

        inst_jump_cache : entity work.trace_jump_cache
            generic map (
                index_bits => TE_CACHE_BITS,
                entry_bits => TE_ADDR_WIDTH
            )
            port map (
                i_clk        => i_clk,
                i_clear      => to_sl(request.kind = TE_SYNC or request.kind = TE_TRAP or i_abort = '1'),
                i_store      => cache_store,
                i_invalidate => cache_invalidate,
                i_address    => curr_address,
                o_hit        => cache_hit
            );

    else generate
        cache_hit <= '0';
    end generate gen_cache;

end architecture rtl;
