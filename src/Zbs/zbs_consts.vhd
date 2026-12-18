-- =============================================================================
-- Constantes da extensão Zbs (instruções de um bit)
--
-- Define a codificação de bclr, bext, binv, bset e das formas com imediato
-- (mesmos funct7 e funct3, opcode OP-IMM) e os códigos de operação da unidade
-- Zbs.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.pipeline_types.all;

package zbs_consts is

    -- Valor de funct7 de bclr, bclri, bext e bexti.
    constant FUNCT7_BCLR_BEXT : funct7_st := "0100100";
    -- Valor de funct7 de binv e binvi.
    constant FUNCT7_BINV      : funct7_st := "0110100";
    -- Valor de funct7 de bset e bseti.
    constant FUNCT7_BSET      : funct7_st := "0010100";

    -- Valor de funct3 de bclr, binv e bset.
    constant FUNCT3_BIT_WRITE : funct3_st := "001";
    -- Valor de funct3 de bext.
    constant FUNCT3_BEXT      : funct3_st := "101";

    -- Código de operação de bclr e bclri.
    constant ZBS_BCLR : alu_op_st := "00001";
    -- Código de operação de bext e bexti.
    constant ZBS_BEXT : alu_op_st := "00010";
    -- Código de operação de binv e binvi.
    constant ZBS_BINV : alu_op_st := "00011";
    -- Código de operação de bset e bseti.
    constant ZBS_BSET : alu_op_st := "00100";

end package zbs_consts;
