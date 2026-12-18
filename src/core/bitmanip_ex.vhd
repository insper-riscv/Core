-- =============================================================================
-- Unidades de manipulação de bits do estágio EX, com um ciclo a mais nas lentas
--
-- Envolve o bitmanip_units. As operações rápidas entram direto no resultado do
-- estágio EX, num ciclo. As lentas (clz, ctz e cpop da Zbb e as três da Zbc)
-- têm caminho longo, então a instrução espera um ciclo em EX: no primeiro, o
-- resultado vai a um registrador e o pipeline é retido (o_wait); no segundo, o
-- registrador entrega o resultado e o pipeline segue. A latência de cada
-- operação é fixa, qualquer que seja o dado.
--
-- A espera já feita (wait_done) fica de pé enquanto outro motivo retém o
-- pipeline, para a instrução não esperar de novo, e uma exceção do estágio MEM
-- que descarta a instrução (i_discard) cancela a espera.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.decode_pkg.all;

entity bitmanip_ex is
    port (
        -- Sinal de clock principal do processador.
        i_clk     : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst     : in    std_logic;
        -- Há instrução no estágio EX (antes do descarte pela exceção de MEM).
        i_valid   : in    std_logic;
        -- Uma exceção do estágio MEM descarta a instrução em EX.
        i_discard : in    std_logic;
        -- O pipeline avança neste ciclo.
        i_run     : in    std_logic;
        -- Unidade que executa a instrução em EX, um bit por unidade.
        i_unit    : in    unit_st;
        -- Código de operação da instrução em EX (alu_op_st).
        i_op      : in    alu_op_st;
        -- Opcode da instrução em EX.
        i_opcode  : in    opcode_st;
        -- Valor de rs1, com o adiantamento já aplicado.
        i_rs1     : in    word_st;
        -- Valor de rs2, com o adiantamento já aplicado.
        i_rs2     : in    word_st;
        -- Imediato da instrução em EX.
        i_imm     : in    word_st;
        -- Resultado da instrução, zero quando ela não é de manipulação de bits ou ainda espera.
        o_result  : out   word_st;
        -- A instrução espera o ciclo a mais, e o pipeline fica retido.
        o_wait    : out   std_logic
    );
end entity bitmanip_ex;

architecture rtl of bitmanip_ex is

    -- Resultado das operações rápidas.
    signal fast_result : word_st;
    -- Resultado das operações lentas, calculado no ciclo da espera.
    signal slow_result : word_st;
    -- A instrução em EX é uma operação lenta.
    signal is_slow     : std_logic;
    -- Resultado das operações lentas, registrado no ciclo da espera.
    signal result_q    : word_st := (others => '0');
    -- Ciclo de espera deste ciclo.
    signal wait_now    : std_logic;
    -- A espera da instrução em EX já aconteceu.
    signal wait_done   : std_logic := '0';

begin

    inst_units : entity work.bitmanip_units
        port map (
            i_unit    => i_unit,
            i_op      => i_op,
            i_opcode  => i_opcode,
            i_rs1     => i_rs1,
            i_rs2     => i_rs2,
            i_imm     => i_imm,
            o_fast    => fast_result,
            o_slow    => slow_result,
            o_is_slow => is_slow
        );

    wait_now <= is_slow and i_valid and (not wait_done) and (not i_discard);
    o_wait   <= wait_now;

    proc_wait_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                wait_done <= '0';
            else
                wait_done <= wait_now or (wait_done and (not i_run));
            end if;
            if wait_now = '1' then
                result_q <= slow_result;
            end if;
        end if;

    end process proc_wait_proc;

    o_result <= fast_result or (result_q and (word_st'range => (is_slow and wait_done)));

end architecture rtl;
