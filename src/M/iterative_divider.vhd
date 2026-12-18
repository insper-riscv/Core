-- =============================================================================
-- Divisor sequencial restaurador, radix 2 ou 4, com saída antecipada (DIV_IMPL = ITER)
--
-- Executa DIV, DIVU, REM e REMU:
--   - i_is_unsigned = '0': DIV e REM (com sinal, truncada em direção a zero)
--   - i_is_unsigned = '1': DIVU e REMU (sem sinal)
--
-- Casos especiais da especificação:
--   - Divisão por zero: o_quotient = todos os bits em '1', o_remainder = i_dividend
--   - Overflow com sinal (menor inteiro / -1): o_quotient = i_dividend, o_remainder = 0
--
-- A cada ciclo o resto parcial recebe os próximos log2(radix) bits do dividendo
-- e dele se subtrai o maior múltiplo do divisor que cabe. Os zeros à esquerda
-- do módulo do dividendo são pulados antes das iterações.
--
-- Latência, do pulso de início ao o_done: 4 + ceil(n / log2(radix)) ciclos, com
-- n o número de bits significativos do módulo do dividendo (no máximo 36 ciclos
-- no radix 2 e 20 no radix 4, em 32 bits), e 3 ciclos nos casos especiais. Os
-- operandos devem ficar estáveis até o ciclo seguinte ao início.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;

entity iterative_divider is
    generic (
        -- Largura em bits de cada operando.
        data_width : positive := XLEN;
        -- Base da divisão, 2 ou 4.
        radix      : positive := 2
    );
    port (
        -- Sinal de clock do sistema.
        i_clk         : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst         : in    std_logic;
        -- Pulso de início da divisão no estágio EX.
        i_start       : in    std_logic;
        -- Pulso que interrompe a operação em curso e volta ao repouso, sem produzir o_done (resultado já conhecido).
        i_abort       : in    std_logic := '0';
        -- Modo de sinal da operação ('0' = DIV/REM com sinal, '1' = DIVU/REMU sem sinal).
        i_is_unsigned : in    std_logic;
        -- Dividendo (rs1).
        i_dividend    : in    std_logic_vector(data_width - 1 downto 0);
        -- Divisor (rs2).
        i_divisor     : in    std_logic_vector(data_width - 1 downto 0);
        -- Quociente (resultado de DIV e DIVU).
        o_quotient    : out   std_logic_vector(data_width - 1 downto 0);
        -- Resto (resultado de REM e REMU).
        o_remainder   : out   std_logic_vector(data_width - 1 downto 0);
        -- Pulso de 1 ciclo indicando que quociente e resto estão prontos.
        o_done        : out   std_logic;
        -- Indica que o divisor está ocupado processando uma operação.
        o_busy        : out   std_logic
    );
end entity iterative_divider;

architecture rtl of iterative_divider is

    -- Bits do quociente por iteração.
    constant STEP       : positive := radix / 2;
    -- Iterações de um dividendo de largura completa.
    constant MAX_ITERS  : positive := data_width / STEP;
    -- Largura das subtrações: o resto deslocado e o bit do empréstimo.
    constant SUB_WIDTH  : positive := data_width + STEP + 1;

    -- Estados da máquina de estados finitos do divisor.
    type state_t is (S_IDLE, S_SPECIAL, S_PREPARE, S_COMPUTE, S_ADJUST_SIGN, S_DONE);

    -- Múltiplos do divisor, de 1 a radix - 1.
    type multiples_t is array (1 to radix - 1) of unsigned(SUB_WIDTH - 1 downto 0);

    -- Estado atual da máquina de estados do divisor.
    signal state : state_t := S_IDLE;

    -- Resto parcial.
    signal rem_reg    : unsigned(data_width - 1 downto 0);
    -- Dividendo ainda não consumido à esquerda e quociente à direita.
    signal quot_reg   : unsigned(data_width - 1 downto 0);
    -- Múltiplos do divisor, calculados antes das iterações.
    signal multiples  : multiples_t;
    -- Módulo do divisor.
    signal div_reg    : unsigned(data_width - 1 downto 0);
    -- Iterações que faltam.
    signal iter_count : natural range 0 to MAX_ITERS;

    -- O quociente sai negado.
    signal negate_quot : std_logic;
    -- O resto sai negado.
    signal negate_rem  : std_logic;

    -- Detecção combinacional de divisão por zero.
    signal detect_div_by_zero : std_logic;
    -- Detecção combinacional de overflow na divisão com sinal.
    signal detect_overflow    : std_logic;

    -- Registrador de saída do quociente final.
    signal q_result : std_logic_vector(data_width - 1 downto 0);
    -- Registrador de saída do resto final.
    signal r_result : std_logic_vector(data_width - 1 downto 0);

    -- Registrador interno de ocupação durante o cálculo.
    signal busy_reg      : std_logic := '0';
    -- Inibidor que impede reinício imediato enquanto i_start permanecer em '1'.
    signal start_inhibit : std_logic := '0';

    -- Iterações necessárias para o dividendo registrado.
    signal needed_iters : natural range 0 to MAX_ITERS;

begin

    assert radix = 2 or radix = 4
        report "iterative_divider: radix aceita 2 ou 4"
        severity failure;

    assert data_width mod STEP = 0
        report "iterative_divider: data_width deve ser multiplo de log2(radix)"
        severity failure;

    -- Sinal o_busy sobe combinacionalmente no mesmo ciclo de i_start em S_IDLE (eager stall).
    o_busy <= '1' when (state = S_IDLE and i_start = '1' and start_inhibit = '0') else busy_reg;

    detect_div_by_zero <= '1' when unsigned(i_divisor) = 0 else '0';

    detect_overflow <= '1' when (i_is_unsigned = '0' and i_dividend(data_width - 1) = '1'
                                 and unsigned(i_dividend(data_width - 2 downto 0)) = 0
                                 and signed(i_divisor) = -1) else
                       '0';

    -- Grupos de STEP bits do dividendo registrado que têm algum bit em '1', contados a partir do mais alto.
    proc_needed : process (all) is
    begin

        needed_iters <= 0;
        for i in 0 to MAX_ITERS - 1 loop
            if quot_reg((i * STEP) + STEP - 1 downto i * STEP) /= 0 then
                needed_iters <= i + 1;
            end if;
        end loop;

    end process proc_needed;

    proc_divider : process (i_clk) is

        -- Resto parcial deslocado com os próximos bits do dividendo.
        variable shifted : unsigned(SUB_WIDTH - 1 downto 0);
        -- Diferença entre o resto deslocado e um múltiplo do divisor.
        variable diff    : unsigned(SUB_WIDTH - 1 downto 0);
        -- Resto escolhido.
        variable chosen  : unsigned(data_width - 1 downto 0);
        -- Dígito do quociente desta iteração.
        variable digit   : natural range 0 to radix - 1;

    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                state         <= S_IDLE;
                start_inhibit <= '0';
                rem_reg       <= (others => '0');
                quot_reg      <= (others => '0');
                div_reg       <= (others => '0');
                multiples     <= (others => (others => '0'));
                iter_count    <= 0;
                negate_quot   <= '0';
                negate_rem    <= '0';
                o_done        <= '0';
                busy_reg      <= '0';
                q_result      <= (others => '0');
                r_result      <= (others => '0');
            elsif i_abort = '1' then
                state    <= S_IDLE;
                busy_reg <= '0';
                o_done   <= '0';
            else

                case state is

                    when S_IDLE =>

                        o_done <= '0';
                        if i_start = '0' then
                            start_inhibit <= '0';
                        end if;
                        if i_start = '1' and start_inhibit = '0' then
                            busy_reg <= '1';

                            if i_is_unsigned = '0' and i_dividend(data_width - 1) = '1' then
                                quot_reg <= unsigned(-signed(i_dividend));
                            else
                                quot_reg <= unsigned(i_dividend);
                            end if;

                            if i_is_unsigned = '0' and i_divisor(data_width - 1) = '1' then
                                div_reg <= unsigned(-signed(i_divisor));
                            else
                                div_reg <= unsigned(i_divisor);
                            end if;

                            negate_quot <= (not i_is_unsigned)
                                and (i_dividend(data_width - 1) xor i_divisor(data_width - 1));
                            negate_rem  <= (not i_is_unsigned) and i_dividend(data_width - 1);

                            if detect_div_by_zero = '1' or detect_overflow = '1' then
                                state <= S_SPECIAL;
                            else
                                state <= S_PREPARE;
                            end if;
                        end if;

                    when S_SPECIAL =>

                        if detect_div_by_zero = '1' then
                            q_result <= (others => '1');
                            r_result <= i_dividend;
                        else
                            q_result <= i_dividend;
                            r_result <= (others => '0');
                        end if;
                        state <= S_DONE;

                    when S_PREPARE =>

                        -- Só deslocamento e soma: o divisor não infere multiplicador.
                        multiples(1) <= resize(div_reg, SUB_WIDTH);
                        for k in 2 to radix - 1 loop
                            if k = 2 then
                                multiples(k) <= shift_left(resize(div_reg, SUB_WIDTH), 1);
                            else
                                multiples(k) <= shift_left(resize(div_reg, SUB_WIDTH), 1) + resize(div_reg, SUB_WIDTH);
                            end if;
                        end loop;

                        rem_reg   <= (others => '0');
                        quot_reg   <= shift_left(quot_reg, (MAX_ITERS - needed_iters) * STEP);
                        iter_count <= needed_iters;
                        if needed_iters = 0 then
                            state <= S_ADJUST_SIGN;
                        else
                            state <= S_COMPUTE;
                        end if;

                    when S_COMPUTE =>

                        shifted := '0' & rem_reg & quot_reg(data_width - 1 downto data_width - STEP);
                        chosen  := shifted(data_width - 1 downto 0);
                        digit   := 0;
                        for k in 1 to radix - 1 loop
                            diff := shifted - multiples(k);
                            if diff(SUB_WIDTH - 1) = '0' then
                                chosen := diff(data_width - 1 downto 0);
                                digit  := k;
                            end if;
                        end loop;

                        rem_reg    <= chosen;
                        quot_reg   <= quot_reg(data_width - STEP - 1 downto 0) & to_unsigned(digit, STEP);
                        iter_count <= iter_count - 1;
                        if iter_count = 1 then
                            state <= S_ADJUST_SIGN;
                        end if;

                    when S_ADJUST_SIGN =>

                        if negate_quot = '1' then
                            q_result <= std_logic_vector(0 - quot_reg);
                        else
                            q_result <= std_logic_vector(quot_reg);
                        end if;

                        if negate_rem = '1' then
                            r_result <= std_logic_vector(0 - rem_reg);
                        else
                            r_result <= std_logic_vector(rem_reg);
                        end if;
                        state <= S_DONE;

                    when S_DONE =>

                        o_done        <= '1';
                        start_inhibit <= '1';
                        busy_reg      <= '0';
                        state         <= S_IDLE;

                end case;

            end if;
        end if;

    end process proc_divider;

    o_quotient  <= q_result;
    o_remainder <= r_result;

end architecture rtl;
