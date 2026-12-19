-- =============================================================================
-- Banco de CSRs dos gatilhos de depuração (extensão Sdtrig)
--
-- tselect, tdata1, tdata2, tdata3, tinfo e tcontrol, e o estado dos gatilhos.
-- Os índices de tselect são, nesta ordem, os DBG_TRIGGERS gatilhos mcontrol6,
-- um icount, um itrigger e um etrigger. Cada índice só aceita o seu tipo, ou o
-- tipo 15 (desligado).
--
-- O modo de depuração reserva um gatilho com dmode: o modo M não muda o que
-- está reservado, e só um gatilho reservado pede a entrada no modo de
-- depuração.
--
-- icount, itrigger e etrigger deixam um disparo pendente, que vale na próxima
-- instrução: icount quando a contagem chega a zero, itrigger e etrigger quando
-- o trap de uma causa escolhida em tdata2 é tomado.
--
-- tcontrol.mte impede que um gatilho de exceção dispare no tratador de trap:
-- o trap o guarda em mpte e o zera, e o MRET o devolve.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.sdtrig_pkg.all;

entity csr_trigger_bank is
    port (
        -- Clock do núcleo.
        i_clk        : in    std_logic;
        -- Reset, ativo em '1'.
        i_rst        : in    std_logic;
        -- Endereço do CSR.
        i_addr       : in    std_logic_vector(11 downto 0);
        -- Valor a escrever.
        i_wdata      : in    word_st;
        -- A escrita vale neste ciclo.
        i_we         : in    std_logic;
        -- O hart está no modo de depuração.
        i_mode       : in    std_logic;
        -- O modo corrente é M.
        i_priv_m     : in    std_logic;
        -- Um trap é tomado para o modo M neste ciclo.
        i_trap_take  : in    std_logic;
        -- Causa desse trap, no formato de mcause.
        i_trap_cause : in    word_st;
        -- Um MRET é executado neste ciclo.
        i_mret_take  : in    std_logic;
        -- Uma instrução terminou neste ciclo, por retirada ou por exceção.
        i_step_done  : in    std_logic;
        -- O disparo pendente foi tomado.
        i_pend_taken : in    std_logic;
        -- O endereço é deste banco.
        o_known      : out   std_logic;
        -- Valor lido.
        o_rdata      : out   word_st;
        -- Configuração dos gatilhos mcontrol6.
        o_cfg        : out   trig_cfg_array_t;
        -- Há disparo pendente.
        o_pending    : out   std_logic;
        -- O disparo pendente entra no modo de depuração.
        o_pend_debug : out   std_logic;
        -- tcontrol.mte.
        o_mte        : out   std_logic
    );
end entity csr_trigger_bank;

architecture rtl of csr_trigger_bank is

    -- Índice do gatilho icount em tselect.
    constant IDX_ICOUNT   : natural := DBG_TRIGGERS;
    -- Índice do gatilho itrigger.
    constant IDX_ITRIGGER : natural := DBG_TRIGGERS + 1;
    -- Índice do gatilho etrigger.
    constant IDX_ETRIGGER : natural := DBG_TRIGGERS + 2;
    -- Quantidade de gatilhos.
    constant TOTAL        : natural := DBG_TRIGGERS + 3;
    -- Bits da contagem de icount.
    constant COUNT_BITS   : natural := 14;

    -- Os gatilhos de evento (icount, itrigger e etrigger), nesta ordem.
    subtype event_st is std_logic_vector(2 downto 0);
    -- Causas escolhidas em tdata2.
    type mask_array_t is array (1 to 2) of word_st;

    -- Índice escolhido em tselect.
    signal select_q    : natural range 0 to TRIG_MAX + 2                  := 0;
    -- dmode dos gatilhos mcontrol6.
    signal dmode_q     : std_logic_vector(TRIG_MAX - 1 downto 0)          := (others => '0');
    -- Gatilho mcontrol6 com o tipo mcontrol6 (e não desligado).
    signal enabled_q   : std_logic_vector(TRIG_MAX - 1 downto 0)          := (others => '0');
    -- Configuração dos gatilhos mcontrol6.
    signal cfg_q       : trig_cfg_array_t                                 := (others => TRIG_CFG_OFF);
    -- dmode dos gatilhos de evento.
    signal ev_dmode_q  : event_st                                         := (others => '0');
    -- Gatilho de evento com o seu tipo (e não desligado).
    signal ev_on_q     : event_st                                         := (others => '0');
    -- mcontrol m dos gatilhos de evento.
    signal ev_m_q      : event_st                                         := (others => '0');
    -- u dos gatilhos de evento.
    signal ev_u_q      : event_st                                         := (others => '0');
    -- Ação dos gatilhos de evento: entrar no modo de depuração.
    signal ev_debug_q  : event_st                                         := (others => '0');
    -- Disparo pendente dos gatilhos de evento.
    signal pending_q   : event_st                                         := (others => '0');
    -- Contagem de icount.
    signal count_q     : unsigned(COUNT_BITS - 1 downto 0)                := (others => '0');
    -- Causas de itrigger (1) e etrigger (2).
    signal causes_q    : mask_array_t                                     := (others => (others => '0'));
    -- tcontrol.mte.
    signal mte_q       : std_logic                                        := '0';
    -- tcontrol.mpte.
    signal mpte_q      : std_logic                                        := '0';
    -- O gatilho de evento vale no modo corrente.
    signal ev_armed    : event_st;
    -- O gatilho escolhido é mcontrol6.
    signal is_match    : boolean;
    -- O gatilho de evento escolhido (0 icount, 1 itrigger, 2 etrigger).
    signal event_index : natural range 0 to 2;
    -- O gatilho escolhido é de evento.
    signal is_event    : boolean;
    -- Valor lido de tdata1.
    signal tdata1      : word_st;
    -- Valor lido de tdata2.
    signal tdata2      : word_st;
    -- Valor lido de tinfo.
    signal tinfo       : word_st;

begin

    is_match    <= select_q < DBG_TRIGGERS;
    is_event    <= select_q >= IDX_ICOUNT and select_q < TOTAL;
    event_index <= select_q - IDX_ICOUNT when (select_q >= IDX_ICOUNT and select_q < TOTAL) else 0;

    gen_armed : for i in 0 to 2 generate
        ev_armed(i) <= ev_on_q(i) and (not i_mode) and
                       ((i_priv_m and ev_m_q(i) and (ev_debug_q(i) or mte_q)) or ((not i_priv_m) and ev_u_q(i)));
    end generate gen_armed;

    -- ---------------------------------------------------------------------------
    -- Leitura
    -- ---------------------------------------------------------------------------

    proc_tdata1 : process (all) is

        -- Valor de tdata1 em montagem.
        variable value : word_st;
        -- Configuração do gatilho mcontrol6 escolhido.
        variable cfg   : trig_cfg_t;

    begin

        value := (others => '0');
        cfg   := TRIG_CFG_OFF;

        if is_match then
            cfg                  := cfg_q(select_q mod TRIG_MAX);
            value(27)            := dmode_q(select_q mod TRIG_MAX);
            value(31 downto 28)  := TYPE_DISABLED;
            if enabled_q(select_q mod TRIG_MAX) = '1' then
                value(31 downto 28) := TYPE_MCONTROL6;
                value(12)           := cfg.debug;
                value(11)           := cfg.chain;
                value(8 downto 7)   := cfg.match;
                value(6)            := cfg.m;
                value(3)            := cfg.u;
                value(2)            := cfg.execute;
                value(1)            := cfg.store;
                value(0)            := cfg.load;
            end if;
        elsif is_event then
            value(27)           := ev_dmode_q(event_index);
            value(31 downto 28) := TYPE_DISABLED;
            if ev_on_q(event_index) = '1' then
                value(9) := ev_m_q(event_index);
                value(6) := ev_u_q(event_index);
                value(0) := ev_debug_q(event_index);

                case event_index is

                    when 0 =>

                        value(31 downto 28) := TYPE_ICOUNT;
                        value(23 downto 10) := std_logic_vector(count_q);
                        value(8)            := pending_q(0);

                    when 1 =>

                        value(31 downto 28) := TYPE_ITRIGGER;

                    when 2 =>

                        value(31 downto 28) := TYPE_ETRIGGER;

                end case;

            end if;
        end if;

        tdata1 <= value;

    end process proc_tdata1;

    proc_tdata2 : process (all) is
    begin

        tdata2 <= (others => '0');
        if is_match then
            tdata2 <= cfg_q(select_q mod TRIG_MAX).value;
        elsif is_event and event_index /= 0 then
            tdata2 <= causes_q(1) when event_index = 1 else causes_q(2);
        end if;

    end process proc_tdata2;

    proc_tinfo : process (all) is
    begin

        -- version 1 (bits 31 a 24); info: o tipo do gatilho e o desligado.
        tinfo     <= (24 => '1', 15 => '1', others => '0');

        if is_match then
            tinfo(6) <= '1';
        elsif is_event then
            tinfo(3 + event_index) <= '1';
        end if;

    end process proc_tinfo;

    proc_read : process (all) is
    begin

        o_known <= '1';
        o_rdata <= (others => '0');

        case i_addr is

            when ADDR_TSELECT =>

                o_rdata <= std_logic_vector(to_unsigned(select_q, XLEN));

            when ADDR_TDATA1 =>

                o_rdata <= tdata1;

            when ADDR_TDATA2 =>

                o_rdata <= tdata2;

            when ADDR_TDATA3 =>

                null;

            when ADDR_TINFO =>

                o_rdata <= tinfo;

            when ADDR_TCONTROL =>

                o_rdata(3) <= mte_q;
                o_rdata(7) <= mpte_q;

            when others =>

                o_known <= '0';

        end case;

    end process proc_read;

    -- ---------------------------------------------------------------------------
    -- Escrita e disparos pendentes
    -- ---------------------------------------------------------------------------

    proc_state : process (i_clk) is

        -- dmode que a escrita pede: só vale no modo de depuração.
        variable dmode : std_logic;
        -- A escrita pede a ação de entrar no modo de depuração.
        variable debug : std_logic;
        -- Gatilho mcontrol6 escolhido.
        variable slot  : natural range 0 to TRIG_MAX - 1;
        -- Código da causa do trap tomado.
        variable code  : natural range 0 to XLEN - 1;

    begin

        if rising_edge(i_clk) then
            slot  := select_q mod TRIG_MAX;
            code  := to_integer(unsigned(i_trap_cause(4 downto 0)));
            dmode := i_wdata(27) and i_mode;

            if i_trap_take = '1' then
                mpte_q <= mte_q;
                mte_q  <= '0';
            elsif i_mret_take = '1' then
                mte_q <= mpte_q;
            end if;

            if i_pend_taken = '1' then
                pending_q <= (others => '0');
            end if;

            if i_step_done = '1' and ev_armed(0) = '1' and count_q /= 0 then
                count_q <= count_q - 1;
                if count_q = 1 then
                    pending_q(0) <= '1';
                end if;
            end if;

            if i_trap_take = '1' then
                if i_trap_cause(XLEN - 1) = '1' then
                    if ev_armed(1) = '1' and causes_q(1)(code) = '1' then
                        pending_q(1) <= '1';
                    end if;
                elsif ev_armed(2) = '1' and causes_q(2)(code) = '1' then
                    pending_q(2) <= '1';
                end if;
            end if;

            if i_we = '1' then

                case i_addr is

                    when ADDR_TSELECT =>

                        if unsigned(i_wdata) < TOTAL then
                            select_q <= to_integer(unsigned(i_wdata(3 downto 0)));
                        end if;

                    when ADDR_TCONTROL =>

                        mte_q  <= i_wdata(3);
                        mpte_q <= i_wdata(7);

                    when ADDR_TDATA1 =>

                        if is_match and (i_mode = '1' or dmode_q(slot) = '0') then
                            debug           := '1' when (dmode = '1' and i_wdata(15 downto 12) = x"1") else '0';
                            dmode_q(slot)   <= dmode;
                            enabled_q(slot) <= '0';
                            cfg_q(slot).execute <= '0';
                            cfg_q(slot).load    <= '0';
                            cfg_q(slot).store   <= '0';
                            cfg_q(slot).m       <= '0';
                            cfg_q(slot).u       <= '0';
                            cfg_q(slot).chain   <= '0';
                            cfg_q(slot).debug   <= '0';
                            if i_wdata(31 downto 28) = TYPE_MCONTROL6 then
                                enabled_q(slot)     <= '1';
                                cfg_q(slot).execute <= i_wdata(2);
                                cfg_q(slot).store   <= i_wdata(1);
                                cfg_q(slot).load    <= i_wdata(0);
                                cfg_q(slot).u       <= i_wdata(3) when ISA_U else '0';
                                cfg_q(slot).m       <= i_wdata(6);
                                cfg_q(slot).chain   <= i_wdata(11);
                                cfg_q(slot).debug   <= debug;
                                -- Comparações que o núcleo não faz viram igualdade.
                                cfg_q(slot).match   <= i_wdata(8 downto 7) when i_wdata(10 downto 9) = "00" else
                                                       MATCH_EQUAL;
                            end if;
                        elsif is_event and (i_mode = '1' or ev_dmode_q(event_index) = '0') then
                            debug := '1' when (dmode = '1' and i_wdata(5 downto 0) = "000001") else '0';
                            ev_dmode_q(event_index) <= dmode;
                            ev_on_q(event_index)    <= '0';
                            ev_debug_q(event_index) <= debug;
                            ev_m_q(event_index)     <= i_wdata(9);
                            ev_u_q(event_index)     <= i_wdata(6) when ISA_U else '0';
                            pending_q(event_index)  <= '0';
                            if event_index = 0 then
                                count_q <= unsigned(i_wdata(23 downto 10));
                                if i_wdata(31 downto 28) = TYPE_ICOUNT then
                                    ev_on_q(0)   <= '1';
                                    pending_q(0) <= i_wdata(8);
                                end if;
                            elsif (event_index = 1 and i_wdata(31 downto 28) = TYPE_ITRIGGER) or
                                  (event_index = 2 and i_wdata(31 downto 28) = TYPE_ETRIGGER) then
                                ev_on_q(event_index) <= '1';
                            end if;
                        end if;

                    when ADDR_TDATA2 =>

                        if is_match and (i_mode = '1' or dmode_q(slot) = '0') then
                            cfg_q(slot).value <= i_wdata;
                            cfg_q(slot).mask  <= std_logic_vector(unsigned(i_wdata) xor (unsigned(i_wdata) + 1));
                        elsif is_event and event_index /= 0 and
                              (i_mode = '1' or ev_dmode_q(event_index) = '0') then
                            if event_index = 1 then
                                causes_q(1) <= i_wdata;
                            else
                                causes_q(2) <= i_wdata;
                            end if;
                        end if;

                    when others =>

                        null;

                end case;

            end if;

            if i_rst = '1' then
                select_q   <= 0;
                dmode_q    <= (others => '0');
                enabled_q  <= (others => '0');
                cfg_q      <= (others => TRIG_CFG_OFF);
                ev_dmode_q <= (others => '0');
                ev_on_q    <= (others => '0');
                ev_m_q     <= (others => '0');
                ev_u_q     <= (others => '0');
                ev_debug_q <= (others => '0');
                pending_q  <= (others => '0');
                count_q    <= (others => '0');
                causes_q   <= (others => (others => '0'));
                mte_q      <= '0';
                mpte_q     <= '0';
            end if;
        end if;

    end process proc_state;

    o_cfg        <= cfg_q;
    o_pending    <= (pending_q(0) or pending_q(1) or pending_q(2)) and (not i_mode);
    o_pend_debug <= (pending_q(0) and ev_debug_q(0)) or (pending_q(1) and ev_debug_q(1)) or
                    (pending_q(2) and ev_debug_q(2));
    o_mte        <= mte_q;

end architecture rtl;
