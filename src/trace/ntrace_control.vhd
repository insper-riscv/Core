-- =============================================================================
-- Algoritmo da N-Trace 1.0 (ntrace_control)
--
-- Os eventos da RHTI passam por duas posições, atual e próximo: a mensagem do evento atual é decidida com o próximo já
-- conhecido, que dá o destino de um salto. Cada evento pede no máximo uma mensagem principal:
--   1. salto por registrador não inferido, ou retorno mal previsto: IndirectBranch, ou a versão com histórico;
--   2. trap: a mesma mensagem, com B-TYPE de exceção ou de interrupção e o endereço do tratador;
--   3. desvio tomado em BTM: DirectBranch; em HTM, um bit no histórico, e ResourceFull quando ele enche;
--   4. fim do trace: ProgTraceCorrelation.
-- O começo manda um ProgTraceSync. Vencido o intervalo, a próxima mensagem de desvio sai na versão Sync. Uma mensagem
-- de desvio igual à anterior só conta para um RepeatBranch, e um histórico cheio igual ao anterior, com o histórico
-- repetido ligado, só conta para um ResourceFull de RCODE 2. Uma contagem pendente sai antes da mensagem que a
-- encerra, que espera um ciclo. O Ownership sai na primeira folga depois de um começo ou de uma mudança de privilégio.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.utils_pkg.all;
use work.pipeline_types.all;
use work.rhti_pkg.all;
use work.etrace_pkg.all;
use work.ntrace_pkg.all;
use work.trace_encoder_pkg.all;

entity ntrace_control is
    port (
        -- Sinal de clock.
        i_clk       : in    std_logic;
        -- Reset ativo em '1', síncrono.
        i_rst       : in    std_logic;
        -- Uma mensagem se perdeu: descarta o estado e recomeça com uma mensagem Error.
        i_lost      : in    std_logic;
        -- Evento da RHTI, com o carimbo de tempo do codificador.
        i_rhti      : in    rhti_instr_t;
        -- O evento entra no trace.
        i_qualified : in    std_logic;
        -- O trace está parado.
        i_stopping  : in    std_logic;
        -- Configuração dos registradores.
        i_config    : in    te_config_t;
        -- Mensagem por empacotar neste ciclo.
        o_message   : out   nt_message_t;
        -- Bit de sinal do endereço da mensagem, para o corte estendido.
        o_sign      : out   std_logic;
        -- Não há evento nem mensagem retidos.
        o_empty     : out   std_logic
    );
end entity ntrace_control;

architecture rtl of ntrace_control is

    -- Bits de um endereço sem o bit 0, como o F-ADDR o envia.
    constant ADDR_W : natural := XLEN - 1;
    -- I-CNT a partir do qual um ResourceFull o esvazia.
    constant ICNT_FULL : natural := 4096;
    -- Há hardware de retorno implícito.
    constant HAS_RETURN : boolean := DBG_TRACE_RETURN_MODE /= NONE;
    -- Bits guardados na pilha: os 16 baixos no modo parcial.
    constant ENTRY_BITS : natural := pick(DBG_TRACE_RETURN_MODE = PARTIAL, 16, ADDR_W);
    -- Bits do contador de sincronização.
    constant SYNC_BITS : natural := 20;

    -- Endereço sem o bit 0.
    subtype address_st is std_logic_vector(ADDR_W - 1 downto 0);

    -- Posições do algoritmo.
    signal curr_q : te_event_t := TE_EVENT_NONE;
    -- next_q do grupo acima.
    signal next_q : te_event_t := TE_EVENT_NONE;
    -- O atual é processado neste ciclo.
    signal process_q : std_logic := '0';
    -- arriving do grupo acima.
    signal arriving : std_logic;
    -- shift do grupo acima.
    signal shift    : std_logic;
    -- O evento que chega abre o trace.
    signal opening : std_logic;

    -- O trace está aberto: já houve um ProgTraceSync.
    signal started_q : std_logic := '0';
    -- Houve perda, e o próximo começo é de um estouro.
    signal overrun_q : std_logic := '0';
    -- Falta enviar o Error.
    signal error_q : std_logic := '0';
    -- Meias-palavras retiradas e não informadas.
    signal icnt_q : unsigned(15 downto 0) := (others => '0');
    -- Histórico com o bit de parada.
    signal hist_q : std_logic_vector(31 downto 0) := x"00000001";
    -- Último histórico cheio e quantas vezes seguidas ele apareceu.
    signal full_q : std_logic_vector(31 downto 0) := (others => '0');
    -- repeats_q do grupo acima.
    signal repeats_q : unsigned(17 downto 0) := (others => '0');
    -- Última mensagem de desvio e quantas iguais se seguiram.
    signal last_message_q : nt_message_t := NT_NONE;
    -- branches_q do grupo acima.
    signal branches_q : unsigned(17 downto 0) := (others => '0');
    -- Último endereço informado.
    signal last_q : address_st := (others => '0');
    -- Último carimbo de tempo informado.
    signal last_time_q : rhti_time_st := (others => '0');
    -- Contador de sincronização.
    signal sync_count_q : unsigned(SYNC_BITS - 1 downto 0) := (others => '0');
    -- A instrução anterior pode inferir um salto em sequência.
    signal previous_q : std_logic := '0';
    -- Falta um Ownership.
    signal owner_q : std_logic := '0';
    -- priv_q do grupo acima.
    signal priv_q : rhti_priv_st := RHTI_PRIV_MACHINE;
    -- Mensagem que espera um ciclo.
    signal delayed_q : nt_message_t := NT_NONE;
    -- delayed_sign_q do grupo acima.
    signal delayed_sign_q : std_logic := '0';

    -- Mensagem principal do ciclo e a contagem que sai antes dela.
    signal main : nt_message_t;
    -- Contagem que sai antes dela.
    signal flush : nt_message_t;
    -- Sinal do endereço.
    signal main_sign : std_logic;
    -- A mensagem principal é uma repetição, só contada.
    signal repeated : std_logic;
    -- A mensagem principal é de sincronização.
    signal synced : std_logic;
    -- O histórico cheio só foi contado.
    signal counted : std_logic;

    -- Evento atual.
    signal curr_trap : boolean;
    -- curr_retired do grupo acima.
    signal curr_retired : boolean;
    -- is_call do grupo acima.
    signal is_call : boolean;
    -- is_swap do grupo acima.
    signal is_swap : boolean;
    -- is_return do grupo acima.
    signal is_return : boolean;
    -- is_branch do grupo acima.
    signal is_branch : boolean;
    -- is_register_jump do grupo acima.
    signal is_register_jump : boolean;
    -- is_direct_jump do grupo acima.
    signal is_direct_jump : boolean;
    -- O destino do salto atual não sai do binário nem da pilha.
    signal needs_address : boolean;
    -- Histórico e I-CNT depois do atual.
    signal hist_next : std_logic_vector(31 downto 0);
    -- icnt_next do grupo acima.
    signal icnt_next : unsigned(15 downto 0);
    -- Modo com histórico.
    signal history : boolean;
    -- sync_due do grupo acima.
    signal sync_due : boolean;
    -- Endereço do próximo evento.
    signal target : address_st;

    -- Pilha de retorno.
    signal stack_clear : std_logic;
    -- stack_push do grupo acima.
    signal stack_push  : std_logic;
    -- stack_pop do grupo acima.
    signal stack_pop   : std_logic;
    -- stack_valid do grupo acima.
    signal stack_valid : std_logic;
    -- stack_top do grupo acima.
    signal stack_top   : std_logic_vector(ENTRY_BITS - 1 downto 0);
    -- link do grupo acima.
    signal link        : std_logic_vector(ENTRY_BITS - 1 downto 0);

    -- Acrescenta um campo variável à mensagem.
    function with_field (
        message : nt_message_t;
        index   : natural;
        value   : std_logic_vector
    ) return nt_message_t is

        -- Mensagem em montagem.
        variable result : nt_message_t := message;

    begin

        result.present(index) := '1';
        result.values(index)  := std_logic_vector(resize(unsigned(value), NT_FIELD_BITS));

        return result;

    end function with_field;

    -- Começa uma mensagem com os campos fixos.
    function message_of (
        tcode : natural;
        fixed : std_logic_vector
    ) return nt_message_t is

        -- Mensagem em montagem.
        variable result : nt_message_t := NT_NONE;

    begin

        result.valid := '1';
        result.tcode := tcode;
        result.width := fixed'length;
        result.fixed := std_logic_vector(resize(unsigned(fixed), 8));

        return result;

    end function message_of;

    -- Acrescenta o carimbo de tempo, inteiro numa sincronização e em diferença nas demais.
    function stamped (
        message : nt_message_t;
        enable  : std_logic;
        full    : boolean;
        now     : rhti_time_st;
        before  : rhti_time_st
    ) return nt_message_t is
    begin

        if enable = '0' or DBG_TRACE_TIME_BITS = 0 or message.valid = '0' then
            return message;
        end if;

        if full then
            return with_field(message, 3, now);
        end if;

        return with_field(message, 3, std_logic_vector(unsigned(now) - unsigned(before)));

    end function stamped;

begin

    history <= i_config.inst_mode = "110";

    arriving <= i_qualified and (i_rhti.iretire or
                    to_sl(i_rhti.itype = RHTI_ITYPE_EXCEPTION or i_rhti.itype = RHTI_ITYPE_INTERRUPT));
    shift    <= arriving or ((i_stopping or (i_rhti.iretire and not i_qualified)) and (curr_q.valid or next_q.valid));
    opening  <= arriving and not started_q and not error_q;

    proc_pipe : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_lost = '1' then
                curr_q    <= TE_EVENT_NONE;
                next_q    <= TE_EVENT_NONE;
                process_q <= '0';
            else
                process_q <= shift and next_q.valid;
                if shift = '1' then
                    curr_q <= next_q;
                    next_q <= TE_EVENT_NONE;
                    if arriving = '1' then
                        next_q.valid <= '1';
                        next_q.rhti  <= i_rhti;
                    end if;
                    -- O que entrou antes da sincronização, depois de uma perda, fica de fora: a mensagem dela
                    -- recomeça do evento que chega agora.
                    if opening = '1' then
                        curr_q <= TE_EVENT_NONE;
                    end if;
                end if;
            end if;
        end if;

    end process proc_pipe;

    curr_retired <= curr_q.valid = '1' and curr_q.rhti.iretire = '1';
    curr_trap    <= curr_q.valid = '1' and curr_q.rhti.iretire = '0';
    is_swap      <= curr_q.rhti.itype = RHTI_ITYPE_COROUTINE_SWAP;
    is_call      <= curr_q.rhti.itype = RHTI_ITYPE_UNINFERABLE_CALL or
                    curr_q.rhti.itype = RHTI_ITYPE_INFERABLE_CALL or is_swap;
    is_return    <= curr_q.rhti.itype = RHTI_ITYPE_RETURN or is_swap;
    is_branch    <= curr_q.rhti.itype = RHTI_ITYPE_TAKEN_BRANCH or curr_q.rhti.itype = RHTI_ITYPE_NOT_TAKEN_BRANCH;

    is_register_jump <= curr_q.rhti.itype = RHTI_ITYPE_TRAP_RETURN or
                        curr_q.rhti.itype = RHTI_ITYPE_UNINFERABLE_CALL or
                        curr_q.rhti.itype = RHTI_ITYPE_UNINFERABLE_JUMP or
                        curr_q.rhti.itype = RHTI_ITYPE_COROUTINE_SWAP or
                        curr_q.rhti.itype = RHTI_ITYPE_RETURN or
                        curr_q.rhti.itype = RHTI_ITYPE_OTHER_UNINFERABLE_JUMP;
    is_direct_jump   <= curr_q.rhti.itype = RHTI_ITYPE_INFERABLE_CALL or
                        curr_q.rhti.itype = RHTI_ITYPE_INFERABLE_JUMP or
                        curr_q.rhti.itype = RHTI_ITYPE_OTHER_INFERABLE_JUMP;

    target <= next_q.rhti.iaddr(XLEN - 1 downto 1);

    -- Um retorno com a pilha não vazia é comparado com o topo; sem pilha, o salto em sequência é inferido.
    needs_address <= curr_retired and is_register_jump and
                     not (HAS_RETURN and i_config.modes.implicit_return = '1' and is_return and stack_valid = '1' and
                          (DBG_TRACE_RETURN_MODE = COUNTER or target(ENTRY_BITS - 1 downto 0) = stack_top)) and
                     not (i_config.modes.sequential_jump = '1' and curr_q.rhti.sijump = '1' and previous_q = '1' and
                          not (HAS_RETURN and i_config.modes.implicit_return = '1' and is_return and
                               stack_valid = '1'));

    icnt_next <= icnt_q + 2 when curr_retired and curr_q.rhti.ilastsize = '1' else
                 icnt_q + 1 when curr_retired else
                 icnt_q;
    hist_next <= hist_q(30 downto 0) & "1" when curr_retired and history and
                     (curr_q.rhti.itype = RHTI_ITYPE_TAKEN_BRANCH or (i_config.all_jumps = '1' and is_direct_jump)) else
                 hist_q(30 downto 0) & "0" when curr_retired and history and
                     curr_q.rhti.itype = RHTI_ITYPE_NOT_TAKEN_BRANCH else
                 hist_q;

    sync_due <= i_config.sync_mode /= "00" and
                sync_count_q >= shift_left(to_unsigned(16, SYNC_BITS), to_integer(unsigned(i_config.sync_max)));

    proc_message : process (all) is

        -- Mensagem principal e contagem anterior a ela.
        variable message : nt_message_t;
        -- earlier do grupo acima.
        variable earlier : nt_message_t;
        -- Campos SYNC e B-TYPE.
        variable reason : std_logic_vector(3 downto 0);
        -- kind do grupo acima.
        variable kind : std_logic_vector(1 downto 0);
        -- Endereço enviado e o sinal dele.
        variable address : address_st;
        -- sign do grupo acima.
        variable sign : std_logic;
        -- A mensagem é de sincronização, repete a anterior ou só conta um histórico.
        variable is_sync : boolean;
        -- same do grupo acima.
        variable same : std_logic;
        -- held do grupo acima.
        variable held : std_logic;

    begin

        message := NT_NONE;
        earlier := NT_NONE;
        reason  := x"2";
        kind    := "00";
        address := target xor last_q;
        sign    := address(ADDR_W - 1);
        is_sync := false;
        same    := '0';
        held    := '0';

        if error_q = '1' then
            -- Fila com lugar: a perda é informada antes da sincronização.
            message := with_field(message_of(NT_ERROR, "0000"), 0, std_logic_vector'("100"));
        elsif opening = '1' then
            reason := x"5";
            if overrun_q = '1' then
                reason := x"7";
            end if;
            address := i_rhti.iaddr(XLEN - 1 downto 1);
            sign    := address(ADDR_W - 1);
            message := with_field(with_field(message_of(NT_SYNC, reason), 0, std_logic_vector'("0")), 1, address);
            is_sync := true;
        elsif process_q = '1' and curr_q.valid = '1' then
            if next_q.valid = '0' then
                -- Fim: EVCODE 4, trace desligado, ou 0 no modo de depuração.
                if history then
                    message := with_field(with_field(message_of(NT_CORRELATION, "01" & "0100"), 0,
                                                     std_logic_vector(icnt_next)), 2, hist_next);
                else
                    message := with_field(message_of(NT_CORRELATION, "00" & "0100"), 0,
                                          std_logic_vector(icnt_next));
                end if;
            elsif curr_trap or needs_address then
                if curr_trap then
                    kind := "10";
                    if curr_q.rhti.itype = RHTI_ITYPE_INTERRUPT then
                        kind := "11";
                    end if;
                end if;

                if sync_due then
                    is_sync := true;
                    address := target;
                    sign    := target(ADDR_W - 1);
                    if history then
                        message := with_field(with_field(with_field(
                            message_of(NT_HISTORY_BRANCH_SYNC, kind & reason), 0, std_logic_vector(icnt_next)), 1,
                            address), 2, hist_next);
                    else
                        message := with_field(with_field(message_of(NT_INDIRECT_BRANCH_SYNC, kind & reason), 0,
                                                         std_logic_vector(icnt_next)), 1, address);
                    end if;
                elsif history then
                    message := with_field(with_field(with_field(message_of(NT_HISTORY_BRANCH, kind), 0,
                                                                std_logic_vector(icnt_next)), 1, address), 2,
                                          hist_next);
                else
                    message := with_field(with_field(message_of(NT_INDIRECT_BRANCH, kind), 0,
                                                     std_logic_vector(icnt_next)), 1, address);
                end if;
            elsif not history and curr_retired and
                  (curr_q.rhti.itype = RHTI_ITYPE_TAKEN_BRANCH or (i_config.all_jumps = '1' and is_direct_jump)) then
                if sync_due then
                    is_sync := true;
                    address := target;
                    sign    := target(ADDR_W - 1);
                    message := with_field(with_field(message_of(NT_DIRECT_BRANCH_SYNC, reason), 0,
                                                     std_logic_vector(icnt_next)), 1, address);
                else
                    message := with_field(message_of(NT_DIRECT_BRANCH, ""), 0, std_logic_vector(icnt_next));
                end if;
            elsif hist_next(31) = '1' then
                if i_config.repeated_history = '1' then
                    if repeats_q /= 0 and hist_next = full_q and repeats_q /= (repeats_q'range => '1') then
                        held := '1';
                    elsif repeats_q /= 0 then
                        message := with_field(with_field(message_of(NT_RESOURCE_FULL, "0010"), 0, full_q), 1,
                                              std_logic_vector(repeats_q));
                    else
                        held := '1';
                    end if;
                else
                    message := with_field(message_of(NT_RESOURCE_FULL, "0001"), 0, hist_next);
                end if;
            elsif icnt_next >= ICNT_FULL then
                message := with_field(message_of(NT_RESOURCE_FULL, "0000"), 0, std_logic_vector(icnt_next));
            end if;

            -- Desvio igual ao anterior: mesmo tipo, I-CNT e histórico, e o mesmo destino.
            if message.valid = '1' and not is_sync and branches_q /= (branches_q'range => '1') and
               message.tcode = last_message_q.tcode and message.fixed = last_message_q.fixed and
               message.values(0) = last_message_q.values(0) and message.values(2) = last_message_q.values(2) and
               (message.tcode = NT_DIRECT_BRANCH or
                ((message.tcode = NT_INDIRECT_BRANCH or message.tcode = NT_HISTORY_BRANCH) and
                 message.values(1) = last_message_q.values(1) and address = (address'range => '0') and
                 kind = "00")) then
                same := '1';
            end if;

            -- Contagens pendentes saem antes da mensagem que as encerra.
            if message.valid = '1' and same = '0' then
                if branches_q /= 0 then
                    earlier := with_field(message_of(NT_REPEAT_BRANCH, ""), 0, std_logic_vector(branches_q));
                elsif repeats_q /= 0 and message.tcode /= NT_RESOURCE_FULL then
                    earlier := with_field(with_field(message_of(NT_RESOURCE_FULL, "0010"), 0, full_q), 1,
                                          std_logic_vector(repeats_q));
                end if;
            end if;
        elsif owner_q = '1' then
            message := with_field(message_of(NT_OWNERSHIP, ""), 0, priv_q & "00");
        end if;

        message := stamped(message, i_config.time_enable, is_sync, i_rhti.timestamp, last_time_q);

        if same = '1' then
            message := NT_NONE;
        end if;

        main      <= message;
        flush     <= earlier;
        main_sign <= sign;
        repeated  <= same;
        synced    <= to_sl(is_sync);
        counted   <= held;

    end process proc_message;

    -- A contagem anterior sai primeiro; a mensagem que ela adia sai no ciclo seguinte, e as que vierem, na fila dela.
    o_message <= delayed_q when delayed_q.valid = '1' else
                 flush when flush.valid = '1' else
                 main;
    o_sign    <= delayed_sign_q when delayed_q.valid = '1' else main_sign;
    o_empty   <= not (curr_q.valid or next_q.valid or delayed_q.valid or error_q);

    proc_state : process (i_clk) is

        -- Há uma mensagem que precisa esperar.
        variable wait_one : boolean;

    begin

        if rising_edge(i_clk) then
            wait_one := main.valid = '1' and (delayed_q.valid = '1' or flush.valid = '1');
            delayed_q <= NT_NONE;
            if wait_one then
                delayed_q      <= main;
                delayed_sign_q <= main_sign;
            end if;

            if process_q = '1' and curr_q.valid = '1' then
                icnt_q     <= icnt_next;
                hist_q     <= hist_next;
                previous_q <= to_sl(curr_retired and synced = '0');
                if repeated = '1' then
                    branches_q <= branches_q + 1;
                    icnt_q     <= (others => '0');
                    hist_q     <= x"00000001";
                end if;
                if counted = '1' then
                    full_q    <= hist_next;
                    repeats_q <= repeats_q + 1;
                    hist_q    <= x"00000001";
                end if;
            end if;

            if main.valid = '1' or repeated = '1' then
                sync_count_q <= sync_count_q + 1;
            end if;

            if main.valid = '1' then
                case main.tcode is

                    when NT_OWNERSHIP =>
                        owner_q <= '0';

                    when NT_ERROR =>
                        error_q <= '0';

                    when NT_RESOURCE_FULL =>
                        if main.fixed(3 downto 0) = "0000" then
                            icnt_q <= (others => '0');
                        elsif main.fixed(3 downto 0) = "0010" then
                            full_q    <= hist_next;
                            repeats_q <= to_unsigned(1, repeats_q'length);
                            hist_q    <= x"00000001";
                        else
                            hist_q <= x"00000001";
                        end if;

                    when others =>
                        icnt_q     <= (others => '0');
                        hist_q     <= x"00000001";
                        repeats_q  <= (others => '0');
                        branches_q <= (others => '0');
                        if main.tcode = NT_DIRECT_BRANCH or main.tcode = NT_INDIRECT_BRANCH or
                           main.tcode = NT_HISTORY_BRANCH then
                            last_message_q <= main;
                        else
                            last_message_q <= NT_NONE;
                        end if;
                        if main.present(1) = '1' then
                            if opening = '1' then
                                last_q <= i_rhti.iaddr(XLEN - 1 downto 1);
                            else
                                last_q <= target;
                            end if;
                        end if;

                end case;

                if synced = '1' then
                    sync_count_q <= (others => '0');
                    previous_q   <= '0';
                    last_time_q  <= i_rhti.timestamp;
                elsif main.present(3) = '1' then
                    last_time_q <= i_rhti.timestamp;
                end if;
            end if;

            if opening = '1' then
                started_q  <= '1';
                overrun_q  <= '0';
                owner_q    <= '1';
                priv_q     <= i_rhti.priv;
            elsif arriving = '1' and i_rhti.priv /= priv_q then
                owner_q <= '1';
                priv_q  <= i_rhti.priv;
            end if;

            -- O Ownership só sai com trTeContext.
            if i_config.ownership = '0' then
                owner_q <= '0';
            end if;

            -- Fim do trace: o próximo evento recomeça.
            if process_q = '1' and curr_q.valid = '1' and next_q.valid = '0' then
                started_q <= '0';
            end if;

            if i_lost = '1' then
                error_q   <= '1';
                overrun_q <= '1';
                started_q <= '0';
            end if;

            if i_rst = '1' or i_lost = '1' then
                delayed_q      <= NT_NONE;
                icnt_q         <= (others => '0');
                hist_q         <= x"00000001";
                repeats_q      <= (others => '0');
                branches_q     <= (others => '0');
                last_message_q <= NT_NONE;
                previous_q     <= '0';
                owner_q        <= '0';
            end if;

            if i_rst = '1' then
                started_q    <= '0';
                overrun_q    <= '0';
                error_q      <= '0';
                sync_count_q <= (others => '0');
                last_q       <= (others => '0');
            end if;
        end if;

    end process proc_state;

    stack_clear <= synced;
    stack_push  <= to_sl(process_q = '1' and curr_retired and is_call and synced = '0');
    stack_pop   <= to_sl(process_q = '1' and curr_retired and is_return and i_config.modes.implicit_return = '1');

    gen_stack : if HAS_RETURN generate

        link <= std_logic_vector(resize(unsigned(curr_q.rhti.iaddr(XLEN - 1 downto 1)) + 2, ENTRY_BITS))
                when curr_q.rhti.ilastsize = '1' else
                std_logic_vector(resize(unsigned(curr_q.rhti.iaddr(XLEN - 1 downto 1)) + 1, ENTRY_BITS));

        inst_return_stack : entity work.trace_return_stack
            generic map (
                depth_bits => pick(DBG_TRACE_RETURN_STACK = 0, 1,
                                   pick(DBG_TRACE_RETURN_STACK > 5, 5, DBG_TRACE_RETURN_STACK)),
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

end architecture rtl;
