-- =============================================================================
-- Unidade integrada de multiplicação e divisão inteira (Extensão RV32M)
--
-- Coordena a execução das 8 instruções da extensão M no estágio EX (com
-- ISA_M falso, só as 4 multiplicações da extensão Zmmul, sem o divisor).
--
-- Cada operando ganha um bit, o de sinal que a instrução pede (MUL e MULH leem
-- os dois com sinal, MULHSU só o rs1 e MULHU nenhum), e o multiplicador é sempre
-- com sinal, de data_width + 1 bits. O circuito vem dos generics:
--
--   mul_impl    Circuito                              Latência (start ao done)
--   FPGA_DSP    `*` com 2 estágios, no bloco DSP      3
--   ASIC_ITER   Booth sequencial, mul_radix 2 ou 4    35 ou 19 (em 32 bits)
--   ASIC_TREE   Booth radix 2 ou 4 e árvore de Dadda  mul_stages + 1
--   ASIC_SYNTH  `*` com mul_stages registradores      mul_stages + 1
--
-- A latência da multiplicação não depende dos operandos. A divisão usa o
-- iterative_divider, de radix div_radix e com saída antecipada: até 36 ciclos
-- no radix 2 e 20 no radix 4, em 32 bits, e 3 nos casos especiais.
--
-- Gera internamente o pulso único de início (start_pulse) no primeiro ciclo em
-- que uma instrução válida da extensão M entra no estágio EX (i_valid = '1' e
-- i_is_muldiv = '1') e mantém o_stall = '1' durante toda a execução e no ciclo
-- de captura do resultado final (inst_result_reg).
--
-- O stall é o OU do pulso de início (combinacional, para parar a instrução já no
-- primeiro ciclo) com um flip-flop que guarda o sinal de ocupado do ciclo anterior.
-- Esse flip-flop cobre os ciclos de cálculo e o de término, e assim o pulso de
-- término não entra na lógica de stall do pipeline. Por isso o stall dura a
-- latência do operador mais 1 ciclo, o da captura do resultado.
--
-- Fusão de pares (recomendação do capítulo da extensão M): ao terminar, cada
-- operação grava num registro os dois operandos, o funct3 e o resultado completo
-- (produto ou o par resto e quociente). Se a instrução seguinte tem os mesmos
-- valores de operandos, é outra operação da mesma família e o registro serve para
-- ela (ver muldiv_fusion), ela não repete o cálculo: no ciclo seguinte ao início a
-- comparação acusa o acerto, a unidade em curso é interrompida e o resultado sai
-- do registro um ciclo depois. O stall dura 3 ciclos (início, comparação e
-- término). O acerto depende só dos valores, então é sempre correto, quaisquer que
-- sejam os registradores de origem e de destino.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.funct3_consts.all;
use work.utils_pkg.all;
use work.muldiv_consts.all;

entity multdiv is
    generic (
        -- Largura em bits dos operandos e do resultado.
        data_width : positive   := XLEN;
        -- Circuito do multiplicador.
        mul_impl   : mul_impl_t := FPGA_DSP;
        -- Base do recodificador Booth de ASIC_ITER e ASIC_TREE, 2 ou 4.
        mul_radix  : positive   := 2;
        -- Estágios de pipeline de ASIC_TREE e ASIC_SYNTH, de 1 a 4.
        mul_stages : positive   := 2;
        -- Base do divisor, 2 ou 4.
        div_radix  : positive   := 2
    );
    port (
        -- Sinal de clock do sistema.
        i_clk       : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst       : in    std_logic := '0';
        -- Indica que há uma instrução válida no estágio EX.
        i_valid     : in    std_logic := '0';
        -- Indica que a instrução no estágio EX pertence à extensão M.
        i_is_muldiv : in    std_logic := '0';
        -- Código funct3 que seleciona a operação (MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU).
        i_funct3    : in    funct3_st;
        -- Primeiro operando (rs1).
        i_a         : in    std_logic_vector(data_width - 1 downto 0);
        -- Segundo operando (rs2).
        i_b         : in    std_logic_vector(data_width - 1 downto 0);
        -- Resultado final registrado ao término da operação.
        o_result    : out   std_logic_vector(data_width - 1 downto 0);
        -- Indica que o estágio EX deve permanecer em stall aguardando o resultado da extensão M.
        o_stall     : out   std_logic;
        -- Indica que o multiplicador ou o divisor está em execução.
        o_busy      : out   std_logic;
        -- Pulso de 1 ciclo indicando conclusão do cálculo.
        o_done      : out   std_logic;
        -- Pulso de 1 ciclo no ciclo de término de uma operação fundida (resultado tirado do registro).
        o_fused     : out   std_logic
    );
end entity multdiv;

architecture rtl of multdiv is

    -- Estado registrado que indica que a instrução M atual no estágio EX já recebeu o pulso de partida.
    signal started_q   : std_logic := '0';
    -- Próximo estado do flip-flop started_q.
    signal started_nxt : std_logic;
    -- Pulso de 1 ciclo que inicia o multiplicador ou divisor no primeiro ciclo da instrução M em EX.
    signal start_pulse : std_logic;
    -- Sinal interno de stall (ativo enquanto busy = '1' ou done = '1').
    signal stall_int   : std_logic;
    -- Cópia registrada de busy_int: vale '1' do ciclo seguinte ao início até o ciclo de término (inclusive).
    signal active_q    : std_logic;
    -- Parte do stall que sobe no mesmo ciclo do início (eager stall), antes de active_q subir.
    signal eager_stall : std_logic;

    -- Indica se o funct3 atual na entrada seleciona uma multiplicação (bit 2 = '0').
    signal is_mult     : std_logic;
    -- Indica se o funct3 atual seleciona divisão/resto sem sinal (DIVU ou REMU).
    signal is_unsigned : std_logic;

    -- Pulso de partida direcionado exclusivamente ao multiplicador.
    signal start_mul : std_logic;
    -- Pulso de partida direcionado exclusivamente ao divisor.
    signal start_div : std_logic;

    -- Código funct3 travado no início da operação (garante seleção estável ao concluir).
    signal funct3_latched : funct3_st;
    -- Indica se a operação travada é uma multiplicação.
    signal is_mult_lat    : std_logic;
    -- Indica se a operação travada seleciona parte alta do produto (MULH, MULHSU, MULHU).
    signal is_mul_hi_lat  : std_logic;
    -- Indica se a operação travada é de resto de divisão (REM, REMU).
    signal is_rem_lat     : std_logic;

    -- Multiplicando com o bit de sinal que a instrução pede.
    signal mul_a : std_logic_vector(data_width downto 0);
    -- Multiplicador com o bit de sinal que a instrução pede.
    signal mul_b : std_logic_vector(data_width downto 0);

    -- Parte baixa do produto.
    signal mul_lo     : std_logic_vector(data_width - 1 downto 0);
    -- Parte alta do produto, já no modo de sinal da instrução.
    signal mul_hi     : std_logic_vector(data_width - 1 downto 0);
    -- Resultado selecionado da multiplicação (parte baixa ou alta).
    signal mul_result : std_logic_vector(data_width - 1 downto 0);

    -- Quociente produzido pelo divisor.
    signal div_quotient  : std_logic_vector(data_width - 1 downto 0);
    -- Resto produzido pelo divisor.
    signal div_remainder : std_logic_vector(data_width - 1 downto 0);
    -- Resultado selecionado da divisão (quociente ou resto).
    signal div_result    : std_logic_vector(data_width - 1 downto 0);

    -- Sinais de estado do multiplicador.
    signal mult_busy : std_logic;
    -- Pulso de conclusão do multiplicador.
    signal mult_done : std_logic;
    -- Sinais de estado do divisor.
    signal div_busy  : std_logic;
    -- Pulso de conclusão do divisor.
    signal div_done  : std_logic;
    -- Sinal interno de ocupação combinando multiplicador e divisor.
    signal busy_int  : std_logic;
    -- Pulso interno de conclusão combinando multiplicador e divisor.
    signal done_int  : std_logic;

    -- Resultado combinacional selecionado no ciclo em que done_int pulsa.
    signal result_mux : std_logic_vector(data_width - 1 downto 0);

    -- Metade baixa do resultado completo da última operação (MUL baixo ou quociente), guardada na fusão.
    signal rec_lo     : std_logic_vector(data_width - 1 downto 0);
    -- Metade alta do resultado completo da última operação (produto alto ou resto).
    signal rec_hi     : std_logic_vector(data_width - 1 downto 0);
    -- Metade baixa do resultado completo da operação que termina, a gravar no registro.
    signal full_lo    : std_logic_vector(data_width - 1 downto 0);
    -- Metade alta do resultado completo da operação que termina, a gravar no registro.
    signal full_hi    : std_logic_vector(data_width - 1 downto 0);
    -- Acerto registrado da fusão: '1' no ciclo de término da operação fundida.
    signal fuse_q     : std_logic;
    -- Próximo valor do flip-flop de ocupado (o acerto zera o ocupado do ciclo de término).
    signal active_nxt : std_logic;
    -- Parte baixa do produto escolhida entre o multiplicador e o registro.
    signal mul_lo_src : std_logic_vector(data_width - 1 downto 0);
    -- Parte alta do produto escolhida entre o multiplicador e o registro.
    signal mul_hi_src : std_logic_vector(data_width - 1 downto 0);
    -- Quociente escolhido entre o divisor e o registro.
    signal div_q_src  : std_logic_vector(data_width - 1 downto 0);
    -- Resto escolhido entre o divisor e o registro.
    signal div_r_src  : std_logic_vector(data_width - 1 downto 0);
    -- Habilita a gravação do resultado: término normal ou término fundido.
    signal result_we  : std_logic;

begin

    assert mul_radix = 2 or mul_radix = 4
        report "multdiv: mul_radix aceita 2 ou 4"
        severity failure;

    assert mul_stages <= 4
        report "multdiv: mul_stages aceita 1 a 4"
        severity failure;

    assert mul_radix = 2 or mul_impl = ASIC_ITER or mul_impl = ASIC_TREE
        report "multdiv: mul_radix 4 exige mul_impl ASIC_ITER ou ASIC_TREE"
        severity failure;

    assert mul_stages = 2 or mul_impl = ASIC_TREE or mul_impl = ASIC_SYNTH
        report "multdiv: mul_stages diferente de 2 exige mul_impl ASIC_TREE ou ASIC_SYNTH"
        severity failure;

    assert div_radix = 2 or div_radix = 4
        report "multdiv: div_radix aceita 2 ou 4"
        severity failure;

    -- Geração de pulso único de partida por instrução M no estágio EX.
    start_pulse <= i_is_muldiv and i_valid and (not started_q);
    started_nxt <= '0' when stall_int = '0' else '1';

    inst_started_ff : entity work.flip_flop
        port map (
            i_d      => started_nxt,
            o_d      => started_q,
            i_enable => '1',
            i_clk    => i_clk,
            i_rst    => i_rst
        );

    -- Decodificação combinacional do funct3 de entrada para disparo imediato (start/busy).
    is_mult     <= '1' when i_funct3(2) = '0' else '0';
    is_unsigned <= '1' when (i_funct3 = FUNCT3_DIVU or i_funct3 = FUNCT3_REMU) else '0';

    start_mul <= start_pulse and is_mult;
    start_div <= start_pulse and (not is_mult);

    -- Registrador que preserva o funct3 da instrução iniciada durante todos os ciclos de cálculo.
    inst_funct3_reg : entity work.generic_register
        generic map (
            data_width => funct3_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => start_pulse,
            i_d      => i_funct3,
            o_d      => funct3_latched
        );

    -- Decodificação baseada no funct3 registrado (estável no ciclo de término done_int).
    is_mult_lat   <= '1' when funct3_latched(2) = '0' else '0';
    is_mul_hi_lat <= '0' when funct3_latched = FUNCT3_MUL else '1';
    is_rem_lat    <= '1' when (funct3_latched = FUNCT3_REM or funct3_latched = FUNCT3_REMU) else '0';

    busy_int <= mult_busy or div_busy;
    done_int <= mult_done or div_done;

    -- O stall é o início combinacional (um ciclo) seguido de um flip-flop que cobre os ciclos de
    -- cálculo e o de término. Assim o pulso de término não atravessa a lógica de stall do pipeline.
    eager_stall <= start_pulse;
    stall_int   <= eager_stall or active_q or fuse_q;

    -- Num acerto a unidade em curso é interrompida no ciclo de término, e o ocupado desse ciclo não se repete.
    active_nxt <= busy_int and (not fuse_q);

    inst_active_ff : entity work.flip_flop
        port map (
            i_d      => active_nxt,
            o_d      => active_q,
            i_enable => '1',
            i_clk    => i_clk,
            i_rst    => i_rst
        );

    o_busy  <= busy_int;
    o_done  <= done_int;
    o_stall <= stall_int;
    o_fused <= fuse_q;

    -- Extensão dos operandos pelo funct3 da entrada, já no ciclo do pulso de início.
    mul_a <= (i_a(data_width - 1) and mul_a_signed(i_funct3)) & i_a;
    mul_b <= (i_b(data_width - 1) and mul_b_signed(i_funct3)) & i_b;

    -- Instância única do multiplicador, escolhida por mul_impl.
    gen_mul : if mul_impl = ASIC_ITER generate

        inst_booth_multiplier : entity work.booth_multiplier_rv32
            generic map (
                data_width => data_width,
                radix      => mul_radix
            )
            port map (
                i_clk          => i_clk,
                i_rst          => i_rst,
                i_start        => start_mul,
                i_abort        => fuse_q,
                i_multiplicand => mul_a,
                i_multiplier   => mul_b,
                o_result_lo    => mul_lo,
                o_result_hi    => mul_hi,
                o_done         => mult_done,
                o_busy         => mult_busy
            );

    elsif mul_impl = ASIC_TREE generate

        inst_tree_multiplier : entity work.tree_multiplier
            generic map (
                data_width => data_width,
                radix      => mul_radix,
                stages     => mul_stages
            )
            port map (
                i_clk          => i_clk,
                i_rst          => i_rst,
                i_start        => start_mul,
                i_abort        => fuse_q,
                i_multiplicand => mul_a,
                i_multiplier   => mul_b,
                o_result_lo    => mul_lo,
                o_result_hi    => mul_hi,
                o_done         => mult_done,
                o_busy         => mult_busy
            );

    else generate

        -- FPGA_DSP (sempre 2 estágios, pelos asserts acima) e ASIC_SYNTH.
        inst_dsp_multiplier : entity work.dsp_multiplier_rv32
            generic map (
                data_width => data_width,
                stages     => mul_stages
            )
            port map (
                i_clk          => i_clk,
                i_rst          => i_rst,
                i_start        => start_mul,
                i_abort        => fuse_q,
                i_multiplicand => mul_a,
                i_multiplier   => mul_b,
                o_result_lo    => mul_lo,
                o_result_hi    => mul_hi,
                o_done         => mult_done,
                o_busy         => mult_busy
            );

    end generate gen_mul;

    -- Instância única do divisor (atende com e sem sinal).

    gen_divider : if ISA_M generate

        inst_divider : entity work.iterative_divider
            generic map (
                data_width => data_width,
                radix      => div_radix
            )
            port map (
                i_clk         => i_clk,
                i_rst         => i_rst,
                i_start       => start_div,
                i_abort       => fuse_q,
                i_is_unsigned => is_unsigned,
                i_dividend    => i_a,
                i_divisor     => i_b,
                o_quotient    => div_quotient,
                o_remainder   => div_remainder,
                o_done        => div_done,
                o_busy        => div_busy
            );

    else generate
        div_quotient  <= (others => '0');
        div_remainder <= (others => '0');
        div_done      <= '0';
        div_busy      <= '0';
    end generate gen_divider;

    inst_mux_mul_res : entity work.mux_2x1
        generic map (
            data_width => data_width
        )
        port map (
            i_d0  => mul_lo_src,
            i_d1  => mul_hi_src,
            i_sel => is_mul_hi_lat,
            o_d   => mul_result
        );

    inst_mux_div_res : entity work.mux_2x1
        generic map (
            data_width => data_width
        )
        port map (
            i_d0  => div_q_src,
            i_d1  => div_r_src,
            i_sel => is_rem_lat,
            o_d   => div_result
        );

    inst_mux_final_res : entity work.mux_2x1
        generic map (
            data_width => data_width
        )
        port map (
            i_d0  => div_result,
            i_d1  => mul_result,
            i_sel => is_mult_lat,
            o_d   => result_mux
        );

    -- Registrador de captura do resultado final no pulso done_int.
    inst_result_reg : entity work.generic_register
        generic map (
            data_width => data_width
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => result_we,
            i_d      => result_mux,
            o_d      => o_result
        );

    result_we <= done_int or fuse_q;

    -- =========================================================================
    -- Fusão de pares: registro da última operação e comparação por valor
    -- =========================================================================

    -- Resultado completo da operação que termina: produto de 64 bits ou o par resto e quociente.
    inst_mux_full_lo : entity work.mux_2x1
        generic map (
            data_width => data_width
        )
        port map (
            i_d0  => div_quotient,
            i_d1  => mul_lo,
            i_sel => is_mult_lat,
            o_d   => full_lo
        );

    inst_mux_full_hi : entity work.mux_2x1
        generic map (
            data_width => data_width
        )
        port map (
            i_d0  => div_remainder,
            i_d1  => mul_hi,
            i_sel => is_mult_lat,
            o_d   => full_hi
        );

    inst_fusion : entity work.muldiv_fusion
        generic map (
            data_width => data_width
        )
        port map (
            i_clk         => i_clk,
            i_rst         => i_rst,
            i_start       => start_pulse,
            i_done        => done_int,
            i_funct3      => i_funct3,
            i_done_funct3 => funct3_latched,
            i_a           => i_a,
            i_b           => i_b,
            i_full_lo     => full_lo,
            i_full_hi     => full_hi,
            o_hit         => open,
            o_fuse        => fuse_q,
            o_rec_lo      => rec_lo,
            o_rec_hi      => rec_hi
        );

    -- No término fundido o resultado completo vem do registro, no lugar das unidades interrompidas.
    inst_mux_mul_lo_src : entity work.mux_2x1
        generic map (
            data_width => data_width
        )
        port map (
            i_d0  => mul_lo,
            i_d1  => rec_lo,
            i_sel => fuse_q,
            o_d   => mul_lo_src
        );

    inst_mux_mul_hi_src : entity work.mux_2x1
        generic map (
            data_width => data_width
        )
        port map (
            i_d0  => mul_hi,
            i_d1  => rec_hi,
            i_sel => fuse_q,
            o_d   => mul_hi_src
        );

    inst_mux_div_q_src : entity work.mux_2x1
        generic map (
            data_width => data_width
        )
        port map (
            i_d0  => div_quotient,
            i_d1  => rec_lo,
            i_sel => fuse_q,
            o_d   => div_q_src
        );

    inst_mux_div_r_src : entity work.mux_2x1
        generic map (
            data_width => data_width
        )
        port map (
            i_d0  => div_remainder,
            i_d1  => rec_hi,
            i_sel => fuse_q,
            o_d   => div_r_src
        );

end architecture rtl;
