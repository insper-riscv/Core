-- =============================================================================
-- Controle do modo de depuração de um hart (extensão Sdext)
--
-- Interface com o Debug Module e a máquina de estados do modo de depuração.
--
-- Parada e retomada:
--   - i_haltreq é de nível. Enquanto vale '1' com o hart rodando, a próxima
--     instrução que chega a EX é abortada e o hart para (o_halted).
--   - i_resethaltreq faz o mesmo na primeira instrução depois do reset.
--   - i_resumereq é de nível e só vale com o hart parado e sem instrução do
--     Debug Module em andamento: o hart sai do modo de depuração e
--     o_resumeack pulsa um ciclo. O Debug Module baixa o pedido ao ver o
--     pulso.
--   - Com dcsr.step, o hart executa uma instrução (ou toma o trap dela) e para
--     de novo, com as interrupções mascaradas enquanto ela não termina.
--   - o_halt_first diz que a parada é conhecida antes de a instrução chegar a
--     EX (passo a passo e parada no reset): ela não executa, mesmo sendo uma
--     que um pedido de parada espera terminar (FENCE.I e as do Zcmp).
--   - o_havereset sobe no reset e desce com i_ackhavereset.
--
-- Instruções no modo de depuração: a transferência acontece no ciclo em que
-- i_instr_valid e o_instr_ready valem '1'. Uma instrução por vez: o_instr_done
-- pulsa quando ela deixa o pipeline, com o_instr_err em '1' se ela terminou em
-- exceção. EBREAK e DRET terminam sem entrar no pipeline, e o DRET também tira
-- o hart do modo de depuração.
--
-- A causa de uma parada segue a prioridade da especificação entre as que
-- chegam por aqui: resethaltreq, haltreq e passo. O EBREAK é decidido no
-- estágio EX, e o pedido de parada aborta a instrução antes dele.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.sdext_pkg.all;

entity debug_ctrl is
    port (
        -- Sinal de clock do núcleo.
        i_clk          : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst          : in    std_logic;
        -- Pedido de parada do Debug Module.
        i_haltreq      : in    std_logic;
        -- Pedido de retomada do Debug Module.
        i_resumereq    : in    std_logic;
        -- Pedido de parada logo depois do reset.
        i_resethaltreq : in    std_logic;
        -- Limpa o_havereset.
        i_ackhavereset : in    std_logic;
        -- O Debug Module oferece uma instrução.
        i_instr_valid  : in    std_logic;
        -- A instrução oferecida é DRET.
        i_dret         : in    std_logic;
        -- A instrução oferecida é EBREAK.
        i_ebreak       : in    std_logic;
        -- IF/ID carrega neste ciclo e não é limpo.
        i_ifid_ready   : in    std_logic;
        -- A instrução em EX deixa o estágio neste ciclo.
        i_ex_leave     : in    std_logic;
        -- A instrução em MEM deixa o estágio neste ciclo.
        i_mem_leave    : in    std_logic;
        -- O hart entra no modo de depuração neste ciclo.
        i_enter        : in    std_logic;
        -- A instrução do modo de depuração terminou em exceção neste ciclo.
        i_exc          : in    std_logic;
        -- dcsr.step.
        i_step         : in    std_logic;
        -- Uma instrução terminou neste ciclo, por retirada ou por trap.
        i_step_done    : in    std_logic;
        -- O hart está no modo de depuração.
        o_mode         : out   std_logic;
        -- Há parada pendente.
        o_halt         : out   std_logic;
        -- Causa da parada pendente.
        o_cause        : out   std_logic_vector(DBG_CAUSE_BITS - 1 downto 0);
        -- A parada pendente vale na primeira instrução que chega a EX.
        o_halt_first   : out   std_logic;
        -- Interrupções mascaradas pelo passo a passo.
        o_irq_block    : out   std_logic;
        -- Pulso de saída do modo de depuração.
        o_resume       : out   std_logic;
        -- O hart está parado.
        o_halted       : out   std_logic;
        -- O hart está rodando.
        o_running      : out   std_logic;
        -- Pulso: o pedido de retomada foi atendido.
        o_resumeack    : out   std_logic;
        -- O hart passou por um reset que o Debug Module ainda não reconheceu.
        o_havereset    : out   std_logic;
        -- A instrução oferecida é aceita neste ciclo.
        o_instr_ready  : out   std_logic;
        -- Pulso: a instrução aceita terminou.
        o_instr_done   : out   std_logic;
        -- Com o_instr_done: a instrução terminou em exceção.
        o_instr_err    : out   std_logic;
        -- Carrega a instrução oferecida em IF/ID neste ciclo.
        o_inject       : out   std_logic
    );
end entity debug_ctrl;

architecture rtl of debug_ctrl is

    -- Onde está a instrução aceita.
    type state_t is (ST_IDLE, ST_BEFORE_EX, ST_IN_MEM);

    -- Estado da instrução do modo de depuração.
    signal state_q     : state_t   := ST_IDLE;
    -- O hart está no modo de depuração.
    signal mode_q      : std_logic := '0';
    -- Pedido de parada registrado.
    signal haltreq_q   : std_logic := '0';
    -- Pedido de parada no reset registrado.
    signal resethalt_q : std_logic := '0';
    -- Nenhuma instrução terminou desde o reset.
    signal first_q     : std_logic := '1';
    -- A instrução do passo a passo terminou.
    signal stepped_q   : std_logic := '0';
    -- Reset ainda não reconhecido.
    signal havereset_q : std_logic := '1';
    -- Pulso de retomada atendida.
    signal resumeack_q : std_logic := '0';
    -- Pulso de instrução terminada.
    signal done_q      : std_logic := '0';
    -- Erro da instrução terminada.
    signal err_q       : std_logic := '0';
    -- Parado e sem instrução em andamento.
    signal idle        : std_logic;
    -- A instrução oferecida termina sem entrar no pipeline.
    signal local_op    : std_logic;
    -- A instrução oferecida é aceita.
    signal accept      : std_logic;
    -- O hart sai do modo de depuração neste ciclo.
    signal resume_now  : std_logic;
    -- Parada logo depois do reset pendente.
    signal reset_halt  : std_logic;

begin

    idle     <= '1' when (mode_q = '1' and state_q = ST_IDLE and i_rst = '0') else '0';
    local_op <= i_dret or i_ebreak;
    accept   <= idle and i_instr_valid and (local_op or i_ifid_ready);

    resume_now <= idle and ((i_resumereq and (not i_instr_valid)) or (i_instr_valid and i_dret));

    reset_halt <= first_q and resethalt_q;

    o_mode      <= mode_q;
    o_halt      <= (not mode_q) and (reset_halt or haltreq_q or stepped_q);
    o_cause     <= DBG_CAUSE_RESETHALT when reset_halt = '1' else
                   DBG_CAUSE_HALTREQ when haltreq_q = '1' else
                   DBG_CAUSE_STEP;
    o_halt_first <= (not mode_q) and (reset_halt or stepped_q);
    o_irq_block  <= (not mode_q) and i_step;
    o_resume    <= resume_now;

    o_halted    <= mode_q;
    o_running   <= (not mode_q) and (not i_rst);
    o_resumeack <= resumeack_q;
    o_havereset <= havereset_q;

    o_instr_ready <= idle and (local_op or i_ifid_ready);
    o_instr_done  <= done_q;
    o_instr_err   <= err_q;
    o_inject      <= accept and (not local_op);

    -- Os pedidos do Debug Module são registrados sem reset, para valerem na primeira instrução depois dele.
    proc_requests : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            haltreq_q   <= i_haltreq;
            resethalt_q <= i_resethaltreq;
        end if;

    end process proc_requests;

    proc_mode : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            resumeack_q <= '0';
            if i_rst = '1' then
                mode_q      <= '0';
                first_q     <= '1';
                stepped_q   <= '0';
                havereset_q <= '1';
            else
                if i_ackhavereset = '1' then
                    havereset_q <= '0';
                end if;
                if i_enter = '1' then
                    mode_q    <= '1';
                    first_q   <= '0';
                    stepped_q <= '0';
                elsif resume_now = '1' then
                    mode_q      <= '0';
                    resumeack_q <= '1';
                elsif mode_q = '0' and i_step_done = '1' then
                    first_q   <= '0';
                    stepped_q <= i_step;
                end if;
            end if;
        end if;

    end process proc_mode;

    proc_instr : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            done_q <= '0';
            err_q  <= '0';
            if i_rst = '1' then
                state_q <= ST_IDLE;
            else

                case state_q is

                    when ST_IDLE =>

                        if accept = '1' then
                            if local_op = '1' then
                                done_q <= '1';
                            else
                                state_q <= ST_BEFORE_EX;
                            end if;
                        end if;

                    when ST_BEFORE_EX =>

                        if i_exc = '1' then
                            state_q <= ST_IDLE;
                            done_q  <= '1';
                            err_q   <= '1';
                        elsif i_ex_leave = '1' then
                            state_q <= ST_IN_MEM;
                        end if;

                    when ST_IN_MEM =>

                        if i_exc = '1' or i_mem_leave = '1' then
                            state_q <= ST_IDLE;
                            done_q  <= '1';
                            err_q   <= i_exc;
                        end if;

                end case;

            end if;
        end if;

    end process proc_instr;

end architecture rtl;
