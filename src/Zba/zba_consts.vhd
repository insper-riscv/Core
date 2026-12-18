-- =============================================================================
-- Constantes da extensão Zba (geração de endereços)
--
-- Define a codificação de sh1add, sh2add e sh3add (capítulo de manipulação de
-- bits do manual não privilegiado) e os códigos de operação que o estágio ID
-- entrega à unidade Zba no campo alu_op_st. Cada unidade de manipulação de bits
-- tem o seu próprio bit de unidade, então os códigos valem só dentro dela.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.pipeline_types.all;

package zba_consts is

    -- Valor de funct7 (bits [31:25]) das três instruções.
    constant FUNCT7_SHADD  : funct7_st := "0010000";
    -- Valor de funct3 de sh1add.
    constant FUNCT3_SH1ADD : funct3_st := "010";
    -- Valor de funct3 de sh2add.
    constant FUNCT3_SH2ADD : funct3_st := "100";
    -- Valor de funct3 de sh3add.
    constant FUNCT3_SH3ADD : funct3_st := "110";

    -- Código de operação de sh1add.
    constant ZBA_SH1ADD : alu_op_st := "00001";
    -- Código de operação de sh2add.
    constant ZBA_SH2ADD : alu_op_st := "00010";
    -- Código de operação de sh3add.
    constant ZBA_SH3ADD : alu_op_st := "00011";

end package zba_consts;
