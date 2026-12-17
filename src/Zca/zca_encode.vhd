-- =============================================================================
-- Montagem de instruções de 32 bits a partir dos campos
--
-- Funções que o descompressor (Zca, Zcb e Zcmop) e o sequenciador do Zcmp usam
-- para escrever a instrução de 32 bits equivalente a uma de 16 bits, nos
-- formatos R, I, S, B (contra x0) e J.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.pipeline_types.all;
use work.opcode_consts.all;

package zca_encode is

    -- Monta uma instrução do formato R.
    function enc_r (
        funct7 : funct7_st;
        rs2    : reg_field_st;
        rs1    : reg_field_st;
        funct3 : funct3_st;
        rd     : reg_field_st;
        opcode : opcode_st
    ) return std_logic_vector;

    -- Monta uma instrução do formato I.
    function enc_i (
        imm    : std_logic_vector(11 downto 0);
        rs1    : reg_field_st;
        funct3 : funct3_st;
        rd     : reg_field_st;
        opcode : opcode_st
    ) return std_logic_vector;

    -- Monta uma instrução do formato S.
    function enc_s (
        imm    : std_logic_vector(11 downto 0);
        rs2    : reg_field_st;
        rs1    : reg_field_st;
        funct3 : funct3_st
    ) return std_logic_vector;

    -- Monta um desvio condicional (formato B) contra x0, com o deslocamento de 13 bits, de bit 0 zero.
    function enc_b (
        imm    : std_logic_vector(12 downto 0);
        rs1    : reg_field_st;
        funct3 : funct3_st
    ) return std_logic_vector;

    -- Monta um JAL (formato J) com o deslocamento de 21 bits, de bit 0 zero.
    function enc_j (
        imm : std_logic_vector(20 downto 0);
        rd  : reg_field_st
    ) return std_logic_vector;

end package zca_encode;

package body zca_encode is

    function enc_r (
        funct7 : funct7_st;
        rs2    : reg_field_st;
        rs1    : reg_field_st;
        funct3 : funct3_st;
        rd     : reg_field_st;
        opcode : opcode_st
    ) return std_logic_vector is
    begin

        return funct7 & rs2 & rs1 & funct3 & rd & opcode;

    end function enc_r;

    function enc_i (
        imm    : std_logic_vector(11 downto 0);
        rs1    : reg_field_st;
        funct3 : funct3_st;
        rd     : reg_field_st;
        opcode : opcode_st
    ) return std_logic_vector is
    begin

        return imm & rs1 & funct3 & rd & opcode;

    end function enc_i;

    function enc_s (
        imm    : std_logic_vector(11 downto 0);
        rs2    : reg_field_st;
        rs1    : reg_field_st;
        funct3 : funct3_st
    ) return std_logic_vector is
    begin

        return imm(11 downto 5) & rs2 & rs1 & funct3 & imm(4 downto 0) & OPCODE_STORE;

    end function enc_s;

    function enc_b (
        imm    : std_logic_vector(12 downto 0);
        rs1    : reg_field_st;
        funct3 : funct3_st
    ) return std_logic_vector is
    begin

        return imm(12) & imm(10 downto 5) & REG_ZERO & rs1 & funct3 & imm(4 downto 1) & imm(11) & OPCODE_BRANCH;

    end function enc_b;

    function enc_j (
        imm : std_logic_vector(20 downto 0);
        rd  : reg_field_st
    ) return std_logic_vector is
    begin

        return imm(20) & imm(10 downto 1) & imm(11) & imm(19 downto 12) & rd & OPCODE_JAL;

    end function enc_j;

end package body zca_encode;
