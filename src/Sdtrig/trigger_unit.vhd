-- =============================================================================
-- Comparação dos gatilhos de depuração no estágio EX (extensão Sdtrig)
--
-- Compara o PC e o endereço efetivo da instrução em EX com os gatilhos
-- mcontrol6 e junta o disparo pendente de icount, itrigger ou etrigger. Todo
-- gatilho dispara antes de a instrução executar.
--
-- O endereço efetivo é comparado depois de registrado, fora do caminho do
-- somador: um load ou store com algum gatilho de dado armado espera um ciclo
-- em EX (o_wait). Sem gatilho de dado armado não há espera.
--
-- Gatilhos encadeados (chain) só disparam quando o seguinte também casa.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.sdtrig_pkg.all;

entity trigger_unit is
    port (
        -- Clock do núcleo.
        i_clk        : in    std_logic;
        -- Reset, ativo em '1'.
        i_rst        : in    std_logic;
        -- Configuração dos gatilhos.
        i_cfg        : in    trig_cfg_array_t;
        -- Há disparo pendente de icount, itrigger ou etrigger.
        i_pending    : in    std_logic;
        -- O disparo pendente entra no modo de depuração.
        i_pend_debug : in    std_logic;
        -- tcontrol.mte: os gatilhos de exceção valem no modo M.
        i_mte        : in    std_logic;
        -- O hart está no modo de depuração.
        i_debug_mode : in    std_logic;
        -- O modo corrente é M.
        i_priv_m     : in    std_logic;
        -- Há uma instrução em EX, mesmo que o pipeline esteja parado.
        i_valid      : in    std_logic;
        -- O pipeline avança: a instrução em EX sai neste ciclo.
        i_run        : in    std_logic;
        -- A instrução em EX é um load.
        i_load       : in    std_logic;
        -- A instrução em EX é um store.
        i_store      : in    std_logic;
        -- PC da instrução em EX.
        i_pc         : in    word_st;
        -- Endereço efetivo do load ou store em EX.
        i_ea         : in    word_st;
        -- A instrução espera o ciclo da comparação do endereço.
        o_wait       : out   std_logic;
        -- Dispara antes das exceções da instrução: execução ou disparo pendente.
        o_fire_exec  : out   std_logic;
        -- Dispara como endereço de load ou store.
        o_fire_data  : out   std_logic;
        -- O disparo entra no modo de depuração.
        o_debug      : out   std_logic;
        -- O disparo é o pendente.
        o_pend_fire  : out   std_logic;
        -- Valor de mtval do disparo de execução.
        o_exec_tval  : out   word_st;
        -- Valor de mtval do disparo de dado.
        o_data_tval  : out   word_st
    );
end entity trigger_unit;

architecture rtl of trigger_unit is

    -- Um bit por gatilho.
    subtype trig_vector_st is std_logic_vector(TRIG_MAX - 1 downto 0);

    -- O gatilho vale no modo corrente.
    signal armed     : trig_vector_st;
    -- O PC casa com o gatilho de execução.
    signal exec_hit  : trig_vector_st;
    -- O endereço casa com o gatilho de load ou store.
    signal data_hit  : trig_vector_st;
    -- O gatilho dispara, já resolvido o encadeamento.
    signal fired     : trig_vector_st;
    -- Algum gatilho de dado armado vale para a instrução em EX.
    signal data_armed : std_logic;
    -- Endereço efetivo registrado no ciclo da espera.
    signal ea_q      : word_st   := (others => '0');
    -- A espera já aconteceu: ea_q é o da instrução em EX.
    signal ready_q   : std_logic := '0';
    -- Espera deste ciclo.
    signal wait_now  : std_logic;

    -- Compara um endereço com um gatilho.

    function matches (
        cfg   : trig_cfg_t;
        value : word_st
    ) return std_logic is
        -- O resultado da comparação escolhida.
        variable hit : boolean;

    begin

        case cfg.match is

            when MATCH_NAPOT =>

                hit := (value or cfg.mask) = (cfg.value or cfg.mask);

            when MATCH_GE =>

                hit := unsigned(value) >= unsigned(cfg.value);

            when MATCH_LT =>

                hit := unsigned(value) < unsigned(cfg.value);

            when others =>

                hit := value = cfg.value;

        end case;

        if hit then
            return '1';
        end if;
        return '0';

    end function matches;

begin

    gen_compare : for i in 0 to TRIG_MAX - 1 generate

        gen_used : if i < DBG_TRIGGERS generate
            -- O gatilho vale no modo corrente: a ação de exceção no modo M depende de tcontrol.mte.
            armed(i) <= (not i_debug_mode) and
                        ((i_priv_m and i_cfg(i).m and (i_cfg(i).debug or i_mte)) or
                            ((not i_priv_m) and i_cfg(i).u));

            exec_hit(i) <= armed(i) and i_cfg(i).execute and matches(i_cfg(i), i_pc);
            data_hit(i) <= armed(i) and ready_q and ((i_cfg(i).load and i_load) or (i_cfg(i).store and i_store)) and
                           matches(i_cfg(i), ea_q);
        end generate gen_used;

        gen_unused : if i >= DBG_TRIGGERS generate
            armed(i)    <= '0';
            exec_hit(i) <= '0';
            data_hit(i) <= '0';
        end generate gen_unused;

    end generate gen_compare;

    proc_armed : process (all) is
    begin

        data_armed <= '0';

        for i in 0 to TRIG_MAX - 1 loop

            if armed(i) = '1' and ((i_cfg(i).load and i_load) or (i_cfg(i).store and i_store)) = '1' then
                data_armed <= '1';
            end if;

        end loop;

    end process proc_armed;

    -- Uma cadeia dispara só se todos os seus gatilhos casam; o disparo fica no último.
    proc_chain : process (all) is

        -- Todos os gatilhos anteriores da cadeia casaram.
        variable chain_ok : std_logic;
        -- Este gatilho casa e a cadeia até ele também.
        variable hit      : std_logic;

    begin

        chain_ok := '1';

        for i in 0 to TRIG_MAX - 1 loop

            hit      := (exec_hit(i) or data_hit(i)) and chain_ok;
            fired(i) <= hit and (not i_cfg(i).chain);
            chain_ok := hit when i_cfg(i).chain = '1' else '1';

        end loop;

    end process proc_chain;

    proc_fire : process (all) is

        -- Algum disparo de execução ou pendente.
        variable exec : std_logic;
        -- Algum disparo de load ou store.
        variable data : std_logic;
        -- Algum dos disparos entra no modo de depuração.
        variable dbg  : std_logic;

    begin

        exec := i_pending;
        data := '0';
        dbg  := i_pending and i_pend_debug;

        for i in 0 to TRIG_MAX - 1 loop

            if fired(i) = '1' then
                exec := exec or exec_hit(i);
                data := data or data_hit(i);
                dbg  := dbg or i_cfg(i).debug;
            end if;

        end loop;

        o_fire_exec <= exec and i_valid;
        o_fire_data <= data and i_valid;
        o_debug     <= dbg;

    end process proc_fire;

    o_pend_fire <= i_pending and i_valid and (not i_debug_mode);

    wait_now <= i_valid and data_armed and (not ready_q) and (not i_pending);

    proc_ea : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                ready_q <= '0';
            else
                ready_q <= wait_now or (ready_q and i_valid and (not i_run));
            end if;
            if wait_now = '1' then
                ea_q <= i_ea;
            end if;
        end if;

    end process proc_ea;

    o_wait      <= wait_now;
    o_exec_tval <= (others => '0') when i_pending = '1' else i_pc;
    o_data_tval <= ea_q;

end architecture rtl;
