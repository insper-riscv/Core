-- =============================================================================
-- Decodificador de instruções da extensão Zbkb e das que a Zbb divide com ela
--
-- Reivindica sempre andn, orn, xnor, rol, ror, rori e rev8, as instruções que a
-- Zbb e a Zbkb têm em comum. Com has_zbkb verdadeiro reivindica também brev8,
-- pack (que com rs2 = x0 é o zext.h da Zbb), packh, zip e unzip. As formas com
-- imediato (rori) levam a quantidade no campo rs2, e o EX a lê dali.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.zbkb_consts.all;
use work.decode_pkg.all;

entity zbkb_decode is
    generic (
        -- Reivindica as instruções que são só da Zbkb (brev8, pack, packh, zip e unzip).
        has_zbkb : boolean := true
    );
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr : in    word_st;
        -- O que a instrução faz, se for reivindicada.
        o_dec   : out   decode_t
    );
end entity zbkb_decode;

architecture rtl of zbkb_decode is

    -- Alias para o campo opcode (bits [6:0]) da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Alias para o campo funct7 (bits [31:25]) da instrução.
    alias funct7 : funct7_st is i_instr(31 downto 25);
    -- Alias para o campo funct3 (bits [14:12]) da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);
    -- Alias para o imediato de 12 bits (bits [31:20]) da instrução.
    alias imm12  : std_logic_vector(11 downto 0) is i_instr(31 downto 20);

    -- Operação de registrador com registrador, zero fora dela.
    signal op_reg : alu_op_st;
    -- Operação com imediato, zero fora dela.
    signal op_imm : alu_op_st;
    -- Operação da instrução, zero quando não é reivindicada.
    signal op     : alu_op_st;
    -- A instrução é reivindicada.
    signal claim  : std_logic;
    -- A instrução lê rs2.
    signal uses_rs2 : std_logic;

begin

    op_reg <= (others => '0') when opcode /= OPCODE_OP else
              ZBKB_ANDN when (funct7 = FUNCT7_LOGIC_NEG and funct3 = FUNCT3_ANDN) else
              ZBKB_ORN when (funct7 = FUNCT7_LOGIC_NEG and funct3 = FUNCT3_ORN) else
              ZBKB_XNOR when (funct7 = FUNCT7_LOGIC_NEG and funct3 = FUNCT3_XNOR) else
              ZBKB_ROL when (funct7 = FUNCT7_ROTATE and funct3 = FUNCT3_ROL) else
              ZBKB_ROR when (funct7 = FUNCT7_ROTATE and funct3 = FUNCT3_ROR) else
              ZBKB_PACK when (has_zbkb and funct7 = FUNCT7_PACK and funct3 = FUNCT3_PACK) else
              ZBKB_PACKH when (has_zbkb and funct7 = FUNCT7_PACK and funct3 = FUNCT3_PACKH) else
              (others => '0');

    op_imm <= (others => '0') when opcode /= OPCODE_OP_IMM else
              ZBKB_ROR when (funct7 = FUNCT7_ROTATE and funct3 = FUNCT3_ROR) else
              ZBKB_REV8 when (imm12 = IMM12_REV8 and funct3 = FUNCT3_PERM_R) else
              ZBKB_BREV8 when (has_zbkb and imm12 = IMM12_BREV8 and funct3 = FUNCT3_PERM_R) else
              ZBKB_ZIP when (has_zbkb and imm12 = IMM12_ZIP and funct3 = FUNCT3_PERM_L) else
              ZBKB_UNZIP when (has_zbkb and imm12 = IMM12_ZIP and funct3 = FUNCT3_PERM_R) else
              (others => '0');

    op       <= op_reg or op_imm;
    claim    <= '0' when op = "00000" else '1';
    uses_rs2 <= '0' when op_reg = "00000" else '1';

    o_dec <= decode_result(claim, UNIT_ZBKB, op, uses_rs2);

end architecture rtl;
