-- =============================================================================
-- Controle dos multiplicadores com pipeline (Extensão M)
--
-- Sequencia um multiplicador de latência fixa com `stages` registradores depois
-- dos registradores de operando. Usado pelo dsp_multiplier_rv32 e pelo
-- tree_multiplier, que assim têm o mesmo contrato de portas e de ciclos.
--
-- Linha do tempo (t0 é o ciclo do pulso de início):
--   t0             o_load carrega os operandos e o_busy já sobe
--   t0+1..t0+stages  o produto atravessa os estágios, com o_busy alto
--   t0+stages+1    o_done, com o resultado estável até o início seguinte
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;

entity mul_pipe_ctrl is
    generic (
        -- Número de registradores entre os operandos registrados e o resultado.
        stages : positive := 2
    );
    port (
        -- Sinal de clock do sistema.
        i_clk   : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst   : in    std_logic;
        -- Pulso de início da multiplicação.
        i_start : in    std_logic;
        -- Pulso que interrompe a operação em curso, sem produzir o_done.
        i_abort : in    std_logic;
        -- Início aceito: habilita os registradores de operando.
        o_load  : out   std_logic;
        -- Pulso de 1 ciclo com o produto pronto.
        o_done  : out   std_logic;
        -- Multiplicador ocupado.
        o_busy  : out   std_logic
    );
end entity mul_pipe_ctrl;

architecture rtl of mul_pipe_ctrl is

    -- Fases do cálculo: o bit K vale '1' no ciclo t0+K.
    signal phase_q   : std_logic_vector(stages downto 1);
    -- Próximo valor das fases.
    signal phase_d   : std_logic_vector(stages downto 1);
    -- Pulso que aceita o início: o multiplicador está livre e o início anterior já foi liberado.
    signal start_ok  : std_logic;
    -- Ocupado durante os ciclos de cálculo.
    signal busy_q    : std_logic;
    -- Próximo valor de busy_q.
    signal busy_d    : std_logic;
    -- Inibidor que impede reinício imediato caso i_start permaneça em '1' ao final.
    signal inhibit_q : std_logic;
    -- Próximo valor de inhibit_q.
    signal inhibit_d : std_logic;
    -- Próximo valor do pulso de término.
    signal done_d    : std_logic;

begin

    start_ok <= i_start and (not inhibit_q) and (not busy_q);

    -- O_busy sobe no mesmo ciclo de i_start em repouso (stall adiantado).
    o_busy <= start_ok or busy_q;
    o_load <= start_ok;

    -- Um abortar zera as fases, o ocupado e o término; o inibidor segue a mesma regra do início.
    gen_phases : for i in 1 to stages generate

        gen_first : if i = 1 generate
            phase_d(i) <= start_ok and (not i_abort);
        else generate
            phase_d(i) <= phase_q(i - 1) and (not i_abort);
        end generate gen_first;

        inst_phase : entity work.flip_flop
            port map (i_d => phase_d(i), o_d => phase_q(i), i_enable => '1', i_clk => i_clk, i_rst => i_rst);

    end generate gen_phases;

    done_d    <= phase_q(stages) and (not i_abort);
    busy_d    <= (start_ok or (busy_q and (not phase_q(stages)))) and (not i_abort);
    inhibit_d <= '1' when phase_q(stages) = '1' else
                 '0' when (busy_q = '0' and i_start = '0') else
                 inhibit_q;

    inst_busy : entity work.flip_flop
        port map (i_d => busy_d, o_d => busy_q, i_enable => '1', i_clk => i_clk, i_rst => i_rst);

    inst_done : entity work.flip_flop
        port map (i_d => done_d, o_d => o_done, i_enable => '1', i_clk => i_clk, i_rst => i_rst);

    inst_inhibit : entity work.flip_flop
        port map (i_d => inhibit_d, o_d => inhibit_q, i_enable => '1', i_clk => i_clk, i_rst => i_rst);

end architecture rtl;
