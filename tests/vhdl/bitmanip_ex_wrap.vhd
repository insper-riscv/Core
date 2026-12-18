-- ============================================================================
-- Envoltório de prova do bitmanip_ex
-- ============================================================================
-- Liga o bitmanip_ex e, com os mesmos operandos, o bitmanip_units, cuja saída
-- combinacional (o_ref) é o resultado que o bitmanip_ex tem de entregar depois
-- da espera. As propriedades formais olham estas portas simples.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.decode_pkg.all;

entity bitmanip_ex_wrap is
    port (
        -- Sinal de clock principal do processador.
        i_clk     : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst     : in    std_logic;
        -- Há instrução no estágio EX.
        i_valid   : in    std_logic;
        -- Uma exceção do estágio MEM descarta a instrução em EX.
        i_discard : in    std_logic;
        -- O pipeline avança neste ciclo.
        i_run     : in    std_logic;
        -- Unidade que executa a instrução em EX.
        i_unit    : in    unit_st;
        -- Código de operação da instrução em EX.
        i_op      : in    alu_op_st;
        -- Opcode da instrução em EX.
        i_opcode  : in    opcode_st;
        -- Valor de rs1.
        i_rs1     : in    word_st;
        -- Valor de rs2.
        i_rs2     : in    word_st;
        -- Imediato da instrução em EX.
        i_imm     : in    word_st;
        -- Resultado do bitmanip_ex.
        o_result  : out   word_st;
        -- A instrução espera o ciclo a mais.
        o_wait    : out   std_logic;
        -- Resultado combinacional do bitmanip_units, a referência.
        o_ref     : out   word_st
    );
end entity bitmanip_ex_wrap;

architecture rtl of bitmanip_ex_wrap is

    -- Resultado das operações rápidas.
    signal fast : word_st;
    -- Resultado das operações lentas.
    signal slow : word_st;

begin

    inst_ex : entity work.bitmanip_ex
        port map (
            i_clk     => i_clk,
            i_rst     => i_rst,
            i_valid   => i_valid,
            i_discard => i_discard,
            i_run     => i_run,
            i_unit    => i_unit,
            i_op      => i_op,
            i_opcode  => i_opcode,
            i_rs1     => i_rs1,
            i_rs2     => i_rs2,
            i_imm     => i_imm,
            o_result  => o_result,
            o_wait    => o_wait
        );

    inst_units : entity work.bitmanip_units
        port map (
            i_unit    => i_unit,
            i_op      => i_op,
            i_opcode  => i_opcode,
            i_rs1     => i_rs1,
            i_rs2     => i_rs2,
            i_imm     => i_imm,
            o_fast    => fast,
            o_slow    => slow,
            o_is_slow => open
        );

    o_ref <= fast or slow;

end architecture rtl;
