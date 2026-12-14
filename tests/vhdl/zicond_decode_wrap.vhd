-- ============================================================================
-- Envoltório de prova do zicond_decode
-- ============================================================================
-- Expõe o claim, a operação, a escrita e o operando rs1 do Zicond.
-- A netlist Verilog do GHDL não nomeia os campos de um record de porta, então
-- as propriedades formais olham estas portas simples.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.decode_pkg.all;

entity zicond_decode_wrap is
    port (
        -- Instrução de 32 bits aplicada ao decodificador.
        i_instr : in    word_st;
        -- A instrução é reivindicada.
        o_is_zicond  : out   std_logic;
        -- Operação da instrução.
        o_alu_op     : out   alu_op_st;
        -- A instrução escreve rd.
        o_we_reg     : out   std_logic;
        -- O primeiro operando é rs1.
        o_sel_pc_rs1 : out   std_logic
    );
end entity zicond_decode_wrap;

architecture rtl of zicond_decode_wrap is

    -- Record devolvido pelo decodificador.
    signal dec : decode_t;

begin

    inst_decode : entity work.zicond_decode
        port map (
            i_instr => i_instr,
            o_dec   => dec
        );

    o_is_zicond <= dec.claim;
    o_alu_op <= dec.op;
    o_we_reg <= dec.we_rd;
    o_sel_pc_rs1 <= dec.sel_pc_rs1;

end architecture rtl;
