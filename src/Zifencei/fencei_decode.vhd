-- ============================================================================
-- Decodificador da instrução FENCE.I da extensão Zifencei
-- ============================================================================
-- Reivindica no estágio ID o FENCE.I (opcode = OPCODE_MISC_MEM e funct3 =
-- FUNCT3_FENCE_I). O record devolvido diz que a unidade é a de sincronização
-- de instruções. A instrução não lê nem escreve registrador.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.decode_pkg.all;

entity fencei_decode is
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr : in    word_st;
        -- O que a instrução faz, se for um FENCE.I.
        o_dec   : out   decode_t
    );
end entity fencei_decode;

architecture rtl of fencei_decode is

    -- Alias para o campo opcode (bits [6:0]) da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Alias para o campo funct3 (bits [14:12]) da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);

    -- A instrução é FENCE.I.
    signal is_fencei : std_logic;

begin

    is_fencei <= '1' when (opcode = OPCODE_MISC_MEM and funct3 = FUNCT3_FENCE_I) else '0';

    o_dec <=
    (
        claim      => is_fencei,
        unit       => (UNIT_FENCEI => is_fencei, others => '0'),
        hint       => '0',
        set_op     => '0',
        op         => (others => '0'),
        set_opcode => '0',
        opcode     => (others => '0'),
        uses_rd    => '0',
        uses_rs1   => '0',
        uses_rs2   => '0',
        we_rd      => '0',
        sel_pc_rs1 => '0',
        hold_rs1   => '0'
    );

end architecture rtl;
