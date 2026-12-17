-- =============================================================================
-- Constantes da extensão Zbkx (permutação por tabela)
--
-- Define a codificação de xperm4 e xperm8 e os códigos de operação da unidade
-- Zbkx.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.pipeline_types.all;

package zbkx_consts is

    -- Valor de funct7 das duas instruções.
    constant FUNCT7_XPERM : funct7_st := "0010100";
    -- Valor de funct3 de xperm4.
    constant FUNCT3_XPERM4 : funct3_st := "010";
    -- Valor de funct3 de xperm8.
    constant FUNCT3_XPERM8 : funct3_st := "100";

    -- Código de operação de xperm4.
    constant ZBKX_XPERM4 : alu_op_st := "00001";
    -- Código de operação de xperm8.
    constant ZBKX_XPERM8 : alu_op_st := "00010";

end package zbkx_consts;
