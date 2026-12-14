-- =============================================================================
-- Constantes de modo do extensor da memória de dados (ext_dmem_op_st)
--
-- Define os códigos de 3 bits (EXT_DMEM_*) que selecionam a largura (palavra,
-- meia-palavra ou byte) e o tipo de extensão (sinal ou zero) nos loads, e a
-- função que diz se um acesso cruza o limite da palavra.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.pipeline_types.all;
use work.byte_mask_consts.all;

package ext_dmem_consts is

    -- Leitura de palavra completa de 32 bits (LW).
    constant EXT_DMEM_LW  : ext_dmem_op_st := "000";
    -- Leitura de meia-palavra de 16 bits com extensão de sinal (LH).
    constant EXT_DMEM_LH  : ext_dmem_op_st := "001";
    -- Leitura de meia-palavra de 16 bits com extensão por zero (LHU).
    constant EXT_DMEM_LHU : ext_dmem_op_st := "010";
    -- Leitura de byte de 8 bits com extensão de sinal (LB).
    constant EXT_DMEM_LB  : ext_dmem_op_st := "011";
    -- Leitura de byte de 8 bits com extensão por zero (LBU).
    constant EXT_DMEM_LBU : ext_dmem_op_st := "100";

    -- Diz se o load ou o store ocupa duas palavras da memória: LW fora do byte 0 e LH ou LHU no byte 3 (loads, pelo
    -- modo de extensão), SW fora do byte 0 e SH no byte 3 (stores, pela máscara de bytes que saiu do store_manager).
    function is_cross_access (
        re      : std_logic;
        we      : std_logic;
        ext_op  : ext_dmem_op_st;
        mask    : byte_mask_st;
        offset  : byte_offset_st
    ) return std_logic;

end package ext_dmem_consts;

package body ext_dmem_consts is

    function is_cross_access (
        re      : std_logic;
        we      : std_logic;
        ext_op  : ext_dmem_op_st;
        mask    : byte_mask_st;
        offset  : byte_offset_st
    ) return std_logic is
    begin

        if re = '1' and
           ((ext_op = EXT_DMEM_LW and offset /= BYTE_OFFSET_0) or
            ((ext_op = EXT_DMEM_LH or ext_op = EXT_DMEM_LHU) and offset = BYTE_OFFSET_3)) then
            return '1';
        end if;

        if we = '1' and
           ((mask = BYTE_MASK_WORD and offset /= BYTE_OFFSET_0) or
            (mask = BYTE_MASK_HALF_HIGH and offset = BYTE_OFFSET_3)) then
            return '1';
        end if;

        return '0';

    end function is_cross_access;

end package body ext_dmem_consts;
