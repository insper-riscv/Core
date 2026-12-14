-- ============================================================================
-- Envoltório de prova do zimop_decode
-- ============================================================================
-- Expõe o claim, a escrita, a operação e o opcode que o Zimop entrega.
-- A netlist Verilog do GHDL não nomeia os campos de um record de porta, então
-- as propriedades formais olham estas portas simples.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.decode_pkg.all;

entity zimop_decode_wrap is
    port (
        -- Instrução de 32 bits aplicada ao decodificador.
        i_instr : in    word_st;
        -- A instrução é reivindicada.
        o_is_zimop   : out   std_logic;
        -- A instrução escreve rd.
        o_we_reg     : out   std_logic;
        -- Operação da ULA.
        o_alu_op     : out   alu_op_st;
        -- Opcode que substitui SYSTEM.
        o_opcode     : out   opcode_st;
        -- A operação substitui a do RV32I.
        o_set_op     : out   std_logic;
        -- O opcode substitui o da instrução.
        o_set_opcode : out   std_logic
    );
end entity zimop_decode_wrap;

architecture rtl of zimop_decode_wrap is

    -- Record devolvido pelo decodificador.
    signal dec : decode_t;

begin

    inst_decode : entity work.zimop_decode
        port map (
            i_instr => i_instr,
            o_dec   => dec
        );

    o_is_zimop <= dec.claim;
    o_we_reg <= dec.we_rd;
    o_alu_op <= dec.op;
    o_opcode <= dec.opcode;
    o_set_op <= dec.set_op;
    o_set_opcode <= dec.set_opcode;

end architecture rtl;
