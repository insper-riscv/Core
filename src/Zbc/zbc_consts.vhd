-- =============================================================================
-- Constantes das extensões Zbc e Zbkc (multiplicação sem transporte)
--
-- Define a codificação de clmul, clmulr e clmulh e os códigos de operação da
-- unidade. A Zbkc tem clmul e clmulh; a Zbc acrescenta clmulr.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.pipeline_types.all;

package zbc_consts is

    -- Valor de funct7 das três instruções (o mesmo de min e max, que têm outros funct3).
    constant FUNCT7_CLMUL  : funct7_st := "0000101";
    -- Valor de funct3 de clmul.
    constant FUNCT3_CLMUL  : funct3_st := "001";
    -- Valor de funct3 de clmulr.
    constant FUNCT3_CLMULR : funct3_st := "010";
    -- Valor de funct3 de clmulh.
    constant FUNCT3_CLMULH : funct3_st := "011";

    -- Código de operação de clmul.
    constant ZBC_CLMUL  : alu_op_st := "00001";
    -- Código de operação de clmulr.
    constant ZBC_CLMULR : alu_op_st := "00010";
    -- Código de operação de clmulh.
    constant ZBC_CLMULH : alu_op_st := "00011";

end package zbc_consts;
