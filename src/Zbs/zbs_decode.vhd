-- =============================================================================
-- Decodificador de instruções da extensão Zbs (instruções de um bit)
--
-- Reivindica bclr, bext, binv e bset (opcode OP) e bclri, bexti, binvi e bseti
-- (opcode OP-IMM, com a posição do bit no campo rs2). No RV32 o bit 25 faz
-- parte do funct7, então uma posição acima de 31 não é reivindicada.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.zbs_consts.all;
use work.decode_pkg.all;

entity zbs_decode is
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr : in    word_st;
        -- O que a instrução faz, se for da extensão Zbs.
        o_dec   : out   decode_t
    );
end entity zbs_decode;

architecture rtl of zbs_decode is

    -- Alias para o campo opcode (bits [6:0]) da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Alias para o campo funct7 (bits [31:25]) da instrução.
    alias funct7 : funct7_st is i_instr(31 downto 25);
    -- Alias para o campo funct3 (bits [14:12]) da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);

    -- A instrução é de registrador ou de imediato, os dois opcodes da extensão.
    signal is_alu   : std_logic;
    -- Operação da instrução, zero fora da extensão.
    signal op       : alu_op_st;
    -- A instrução é da extensão.
    signal claim    : std_logic;
    -- A instrução lê rs2.
    signal uses_rs2 : std_logic;

begin

    is_alu <= '1' when (opcode = OPCODE_OP or opcode = OPCODE_OP_IMM) else '0';

    op <= (others => '0') when is_alu = '0' else
          ZBS_BCLR when (funct7 = FUNCT7_BCLR_BEXT and funct3 = FUNCT3_BIT_WRITE) else
          ZBS_BEXT when (funct7 = FUNCT7_BCLR_BEXT and funct3 = FUNCT3_BEXT) else
          ZBS_BINV when (funct7 = FUNCT7_BINV and funct3 = FUNCT3_BIT_WRITE) else
          ZBS_BSET when (funct7 = FUNCT7_BSET and funct3 = FUNCT3_BIT_WRITE) else
          (others => '0');

    claim    <= '0' when op = "00000" else '1';
    uses_rs2 <= '1' when opcode = OPCODE_OP else '0';

    o_dec <= decode_result(claim, UNIT_ZBS, op, uses_rs2);

end architecture rtl;
