-- =============================================================================
-- Multiplicador sequencial de Booth, radix 2 ou 4 (MUL_IMPL = ASIC_ITER)
--
-- Mesma interface e mesmo contrato dos demais multiplicadores: o produto com
-- sinal de dois operandos de data_width + 1 bits, dividido em parte baixa e
-- parte alta de data_width bits. A cada ciclo um dígito Booth do multiplicador
-- soma uma parcela ao acumulador, que se desloca de um bit (radix 2) ou de dois
-- (radix 4).
--
-- Latência, do pulso de início ao o_done: iterações + 2 ciclos, com
-- data_width + 1 iterações no radix 2 (35 ciclos em 32 bits) e
-- ceil((data_width + 1) / 2) no radix 4 (19 ciclos em 32 bits), sempre a mesma
-- quaisquer que sejam os operandos.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.muldiv_consts.all;

entity booth_multiplier_rv32 is
    generic (
        -- Largura em bits de cada operando da instrução.
        data_width : positive := XLEN;
        -- Base do recodificador Booth, 2 ou 4.
        radix      : positive := 2
    );
    port (
        -- Sinal de clock do sistema.
        i_clk          : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst          : in    std_logic;
        -- Pulso de início da multiplicação no estágio EX.
        i_start        : in    std_logic;
        -- Pulso que interrompe a operação em curso e volta ao repouso, sem produzir o_done (resultado já conhecido).
        i_abort        : in    std_logic := '0';
        -- Multiplicando estendido em um bit (rs1).
        i_multiplicand : in    std_logic_vector(data_width downto 0);
        -- Multiplicador estendido em um bit (rs2).
        i_multiplier   : in    std_logic_vector(data_width downto 0);
        -- Parte baixa do produto (resultado da instrução MUL).
        o_result_lo    : out   std_logic_vector(data_width - 1 downto 0);
        -- Parte alta do produto (resultado de MULH, MULHSU e MULHU).
        o_result_hi    : out   std_logic_vector(data_width - 1 downto 0);
        -- Pulso de 1 ciclo indicando que o produto está pronto.
        o_done         : out   std_logic;
        -- Indica que o multiplicador está ocupado processando uma operação.
        o_busy         : out   std_logic
    );
end entity booth_multiplier_rv32;

architecture rtl of booth_multiplier_rv32 is

    -- Bits do multiplicador consumidos por iteração.
    constant STEP       : positive := radix / 2;
    -- Número de iterações.
    constant ITERATIONS : positive := (data_width + STEP) / STEP;
    -- Largura do registrador do multiplicador, múltipla do passo.
    constant Q_WIDTH    : positive := ITERATIONS * STEP;
    -- Largura do acumulador: a do multiplicando mais o passo.
    constant ACC_WIDTH  : positive := data_width + 1 + STEP;

    -- Estados da máquina de estados finitos do multiplicador.
    type state_t is (S_IDLE, S_COMPUTE, S_DONE);

    -- Estado atual da máquina de estados do multiplicador.
    signal state : state_t := S_IDLE;

    -- Acumulador parcial superior.
    signal acc_reg      : signed(ACC_WIDTH - 1 downto 0);
    -- Registrador de deslocamento do multiplicador.
    signal q_reg        : std_logic_vector(Q_WIDTH - 1 downto 0);
    -- Bit à direita do multiplicador para a recodificação de Booth.
    signal q_minus1_reg : std_logic;
    -- Multiplicando registrado.
    signal m_reg        : std_logic_vector(data_width downto 0);
    -- Contador de iterações.
    signal iter_count   : natural range 0 to ITERATIONS - 1;
    -- Seleção do dígito Booth desta iteração.
    signal digit        : booth_sel_st;
    -- Grupo de bits recodificado nesta iteração.
    signal group_bits   : std_logic_vector(2 downto 0);
    -- Registrador interno de ocupação durante os estados S_COMPUTE e S_DONE.
    signal busy_reg     : std_logic := '0';
    -- Inibidor que impede reinício imediato caso i_start permaneça em '1' ao final.
    signal start_inhibit : std_logic := '0';

    -- Acumulador e multiplicador juntos, de onde saem as duas metades do produto.
    signal product      : std_logic_vector(ACC_WIDTH + Q_WIDTH - 1 downto 0);

begin

    assert radix = 2 or radix = 4
        report "booth_multiplier_rv32: radix aceita 2 ou 4"
        severity failure;

    gen_radix4 : if STEP = 2 generate
        group_bits <= q_reg(1) & q_reg(0) & q_minus1_reg;
    else generate
        group_bits <= q_reg(0) & q_reg(0) & q_minus1_reg;
    end generate gen_radix4;

    digit <= booth_recode(group_bits);

    -- Sinal o_busy sobe combinacionalmente no mesmo ciclo de i_start em S_IDLE (eager stall).
    o_busy <= '1' when (state = S_IDLE and i_start = '1' and start_inhibit = '0') else busy_reg;

    proc_booth : process (i_clk) is

        -- Acumulador com a parcela deste dígito somada.
        variable acc_next : signed(ACC_WIDTH - 1 downto 0);
        -- Vai-um que completa o complemento de dois de uma parcela negativa.
        variable carry    : natural range 0 to 1;

    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                state         <= S_IDLE;
                start_inhibit <= '0';
                acc_reg       <= (others => '0');
                q_reg         <= (others => '0');
                q_minus1_reg  <= '0';
                m_reg         <= (others => '0');
                iter_count    <= 0;
                o_done        <= '0';
                busy_reg      <= '0';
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
                            acc_reg      <= (others => '0');
                            q_reg        <= std_logic_vector(resize(signed(i_multiplier), Q_WIDTH));
                            q_minus1_reg <= '0';
                            m_reg        <= i_multiplicand;
                            iter_count   <= 0;
                            state        <= S_COMPUTE;
                            busy_reg     <= '1';
                        end if;

                    when S_COMPUTE =>

                        carry := 0;
                        if digit(BOOTH_NEG) = '1' then
                            carry := 1;
                        end if;
                        acc_next := acc_reg + resize(signed(booth_addend(m_reg, digit)), ACC_WIDTH) + carry;

                        -- Deslocamento aritmético de STEP bits sobre o acumulador e o multiplicador.
                        acc_reg      <= shift_right(acc_next, STEP);
                        q_reg        <= std_logic_vector(acc_next(STEP - 1 downto 0)) & q_reg(Q_WIDTH - 1 downto STEP);
                        q_minus1_reg <= q_reg(STEP - 1);

                        if iter_count = ITERATIONS - 1 then
                            state <= S_DONE;
                        else
                            iter_count <= iter_count + 1;
                        end if;

                    when S_DONE =>

                        o_done        <= '1';
                        busy_reg      <= '0';
                        start_inhibit <= '1';
                        state         <= S_IDLE;

                end case;

            end if;
        end if;

    end process proc_booth;

    product     <= std_logic_vector(acc_reg) & q_reg;
    o_result_lo <= product(data_width - 1 downto 0);
    o_result_hi <= product((2 * data_width) - 1 downto data_width);

end architecture rtl;
