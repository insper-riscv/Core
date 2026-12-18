-- =============================================================================
-- Constantes da extensão Zbkb (manipulação de bits para criptografia)
--
-- Define a codificação das instruções da Zbkb e os códigos de operação da
-- unidade Zbkb. andn, orn, xnor, rol, ror, rori e rev8 também são da Zbb, que
-- usa esta mesma codificação e esta mesma unidade.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.pipeline_types.all;

package zbkb_consts is

    -- Valor de funct7 de andn, orn e xnor.
    constant FUNCT7_LOGIC_NEG : funct7_st := "0100000";
    -- Valor de funct7 de rol, ror e rori.
    constant FUNCT7_ROTATE    : funct7_st := "0110000";
    -- Valor de funct7 de pack e packh.
    constant FUNCT7_PACK      : funct7_st := "0000100";

    -- Valor de funct3 de andn.
    constant FUNCT3_ANDN  : funct3_st := "111";
    -- Valor de funct3 de orn.
    constant FUNCT3_ORN   : funct3_st := "110";
    -- Valor de funct3 de xnor.
    constant FUNCT3_XNOR  : funct3_st := "100";
    -- Valor de funct3 de rol.
    constant FUNCT3_ROL   : funct3_st := "001";
    -- Valor de funct3 de ror e rori.
    constant FUNCT3_ROR   : funct3_st := "101";
    -- Valor de funct3 de pack.
    constant FUNCT3_PACK  : funct3_st := "100";
    -- Valor de funct3 de packh.
    constant FUNCT3_PACKH : funct3_st := "111";
    -- Valor de funct3 de rev8, brev8 e unzip.
    constant FUNCT3_PERM_R : funct3_st := "101";
    -- Valor de funct3 de zip.
    constant FUNCT3_PERM_L : funct3_st := "001";

    -- Imediato (bits [31:20]) de rev8 no RV32.
    constant IMM12_REV8  : std_logic_vector(11 downto 0) := x"698";
    -- Imediato de brev8.
    constant IMM12_BREV8 : std_logic_vector(11 downto 0) := x"687";
    -- Imediato de zip e unzip, que se distinguem pelo funct3.
    constant IMM12_ZIP   : std_logic_vector(11 downto 0) := x"08F";

    -- Código de operação de andn.
    constant ZBKB_ANDN  : alu_op_st := "00001";
    -- Código de operação de orn.
    constant ZBKB_ORN   : alu_op_st := "00010";
    -- Código de operação de xnor.
    constant ZBKB_XNOR  : alu_op_st := "00011";
    -- Código de operação de rol.
    constant ZBKB_ROL   : alu_op_st := "00100";
    -- Código de operação de ror e rori.
    constant ZBKB_ROR   : alu_op_st := "00101";
    -- Código de operação de rev8.
    constant ZBKB_REV8  : alu_op_st := "00110";
    -- Código de operação de brev8.
    constant ZBKB_BREV8 : alu_op_st := "00111";
    -- Código de operação de pack.
    constant ZBKB_PACK  : alu_op_st := "01000";
    -- Código de operação de packh.
    constant ZBKB_PACKH : alu_op_st := "01001";
    -- Código de operação de zip.
    constant ZBKB_ZIP   : alu_op_st := "01010";
    -- Código de operação de unzip.
    constant ZBKB_UNZIP : alu_op_st := "01011";

end package zbkb_consts;
