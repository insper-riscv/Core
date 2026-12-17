-- =============================================================================
-- Constantes da extensão Zbb (manipulação básica de bits)
--
-- Define a codificação das instruções que são só da Zbb (clz, ctz, cpop,
-- sext.b, sext.h, zext.h, max, maxu, min, minu e orc.b) e os códigos de
-- operação da unidade Zbb. As instruções que a Zbb divide com a Zbkb (andn,
-- orn, xnor, rol, ror, rori e rev8) estão em zbkb_consts.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.pipeline_types.all;

package zbb_consts is

    -- Valor de funct7 de max, maxu, min e minu.
    constant FUNCT7_MINMAX : funct7_st := "0000101";
    -- Valor de funct7 de zext.h (a mesma codificação de pack com rs2 = x0).
    constant FUNCT7_ZEXTH  : funct7_st := "0000100";
    -- Valor de funct7 das operações unárias de OP-IMM (clz, ctz, cpop, sext.b e sext.h).
    constant FUNCT7_UNARY  : funct7_st := "0110000";

    -- Valor de funct3 das operações unárias de contagem e de extensão de sinal.
    constant FUNCT3_UNARY : funct3_st := "001";
    -- Valor de funct3 de zext.h.
    constant FUNCT3_ZEXTH : funct3_st := "100";
    -- Valor de funct3 de min.
    constant FUNCT3_MIN   : funct3_st := "100";
    -- Valor de funct3 de minu.
    constant FUNCT3_MINU  : funct3_st := "101";
    -- Valor de funct3 de max.
    constant FUNCT3_MAX   : funct3_st := "110";
    -- Valor de funct3 de maxu.
    constant FUNCT3_MAXU  : funct3_st := "111";
    -- Valor de funct3 de orc.b.
    constant FUNCT3_ORCB  : funct3_st := "101";

    -- Campo rs2 (bits [24:20]) de clz.
    constant RS2_CLZ   : reg_field_st := "00000";
    -- Campo rs2 de ctz.
    constant RS2_CTZ   : reg_field_st := "00001";
    -- Campo rs2 de cpop.
    constant RS2_CPOP  : reg_field_st := "00010";
    -- Campo rs2 de sext.b.
    constant RS2_SEXTB : reg_field_st := "00100";
    -- Campo rs2 de sext.h.
    constant RS2_SEXTH : reg_field_st := "00101";

    -- Imediato (bits [31:20]) de orc.b.
    constant IMM12_ORCB : std_logic_vector(11 downto 0) := x"287";

    -- Código de operação de clz.
    constant ZBB_CLZ   : alu_op_st := "00001";
    -- Código de operação de ctz.
    constant ZBB_CTZ   : alu_op_st := "00010";
    -- Código de operação de cpop.
    constant ZBB_CPOP  : alu_op_st := "00011";
    -- Código de operação de sext.b.
    constant ZBB_SEXTB : alu_op_st := "00100";
    -- Código de operação de sext.h.
    constant ZBB_SEXTH : alu_op_st := "00101";
    -- Código de operação de zext.h.
    constant ZBB_ZEXTH : alu_op_st := "00110";
    -- Código de operação de orc.b.
    constant ZBB_ORCB  : alu_op_st := "00111";
    -- Código de operação de min.
    constant ZBB_MIN   : alu_op_st := "01000";
    -- Código de operação de minu.
    constant ZBB_MINU  : alu_op_st := "01001";
    -- Código de operação de max.
    constant ZBB_MAX   : alu_op_st := "01010";
    -- Código de operação de maxu.
    constant ZBB_MAXU  : alu_op_st := "01011";

end package zbb_consts;
