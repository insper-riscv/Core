-- =============================================================================
-- Constantes das instruções comprimidas (Zca, Zcb e Zcmop)
--
-- Campos fixos das codificações de 16 bits do Volume I, capítulos "C" e "Zc*":
-- o quadrante (bits [1:0]), o funct3 (bits [15:13]) e os campos que separam as
-- instruções dentro de um grupo. Só o RV32 é coberto.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;

package zca_consts is

    -- Quadrante 0 (bits [1:0]).
    constant C_QUADRANT_0 : std_logic_vector(1 downto 0) := "00";
    -- Quadrante 1.
    constant C_QUADRANT_1 : std_logic_vector(1 downto 0) := "01";
    -- Quadrante 2.
    constant C_QUADRANT_2 : std_logic_vector(1 downto 0) := "10";

    -- funct3 de c.addi4spn (quadrante 0), c.addi (quadrante 1) e c.slli (quadrante 2).
    constant C_FUNCT3_000 : funct3_st := "000";
    -- funct3 de c.jal (quadrante 1).
    constant C_FUNCT3_001 : funct3_st := "001";
    -- funct3 de c.lw, c.li e c.lwsp.
    constant C_FUNCT3_010 : funct3_st := "010";
    -- funct3 de c.lui e c.addi16sp.
    constant C_FUNCT3_011 : funct3_st := "011";
    -- funct3 das formas Zcb de memória (quadrante 0), da aritmética (quadrante 1) e de c.jr a c.add (quadrante 2).
    constant C_FUNCT3_100 : funct3_st := "100";
    -- funct3 de c.j (quadrante 1).
    constant C_FUNCT3_101 : funct3_st := "101";
    -- funct3 de c.sw, c.beqz e c.swsp.
    constant C_FUNCT3_110 : funct3_st := "110";
    -- funct3 de c.bnez.
    constant C_FUNCT3_111 : funct3_st := "111";

    -- funct6 baixo (bits [12:10]) de c.lbu.
    constant C_ZCB_LBU : std_logic_vector(2 downto 0) := "000";
    -- Bits [12:10] de c.lhu e c.lh.
    constant C_ZCB_LH : std_logic_vector(2 downto 0) := "001";
    -- Bits [12:10] de c.sb.
    constant C_ZCB_SB : std_logic_vector(2 downto 0) := "010";
    -- Bits [12:10] de c.sh.
    constant C_ZCB_SH : std_logic_vector(2 downto 0) := "011";

    -- Bits [11:10] de c.srli.
    constant C_ALU_SRLI : std_logic_vector(1 downto 0) := "00";
    -- Bits [11:10] de c.srai.
    constant C_ALU_SRAI : std_logic_vector(1 downto 0) := "01";
    -- Bits [11:10] de c.andi.
    constant C_ALU_ANDI : std_logic_vector(1 downto 0) := "10";

    -- Bits [6:5] de c.sub (e, com o bit 12 em 1, de c.mul).
    constant C_ALU_SUB_MUL : std_logic_vector(1 downto 0) := "10";
    -- Bits [6:5] de c.sub com o bit 12 em 0.
    constant C_ALU_SUB : std_logic_vector(1 downto 0) := "00";
    -- Bits [6:5] de c.xor.
    constant C_ALU_XOR : std_logic_vector(1 downto 0) := "01";
    -- Bits [6:5] de c.or.
    constant C_ALU_OR : std_logic_vector(1 downto 0) := "10";
    -- Bits [6:5] das operações de um operando do Zcb (bit 12 em 1).
    constant C_ALU_UNARY : std_logic_vector(1 downto 0) := "11";

    -- Bits [4:2] de c.zext.b.
    constant C_UNARY_ZEXT_B : std_logic_vector(2 downto 0) := "000";
    -- Bits [4:2] de c.sext.b.
    constant C_UNARY_SEXT_B : std_logic_vector(2 downto 0) := "001";
    -- Bits [4:2] de c.zext.h.
    constant C_UNARY_ZEXT_H : std_logic_vector(2 downto 0) := "010";
    -- Bits [4:2] de c.sext.h.
    constant C_UNARY_SEXT_H : std_logic_vector(2 downto 0) := "011";
    -- Bits [4:2] de c.not.
    constant C_UNARY_NOT : std_logic_vector(2 downto 0) := "101";

    -- funct7 de sext.b e sext.h (Zbb), que ocupam o OP-IMM com funct3 de SLLI.
    constant C_FUNCT7_SEXT : funct7_st := "0110000";
    -- Campo rs2 de sext.b.
    constant C_RS2_SEXT_B : reg_field_st := "00100";
    -- Campo rs2 de sext.h.
    constant C_RS2_SEXT_H : reg_field_st := "00101";
    -- funct7 de zext.h no RV32 (pack rd, rs1, x0, do Zbb).
    constant C_FUNCT7_ZEXT_H : funct7_st := "0000100";

    -- Índice de x1 (ra), o registrador de ligação de c.jal e c.jalr.
    constant C_REG_RA : reg_field_st := "00001";
    -- Índice de x10 (a0), o primeiro registrador de argumento.
    constant C_REG_A0 : reg_field_st := "01010";
    -- Índice de x11 (a1), o segundo registrador de argumento.
    constant C_REG_A1 : reg_field_st := "01011";
    -- Índice de x2 (sp), a base das formas relativas à pilha.
    constant C_REG_SP : reg_field_st := "00010";

    -- Passo de uma palavra de instrução, em bytes.
    constant C_WORD_STEP : word_st := std_logic_vector(to_unsigned(4, XLEN));

    -- Palavra ilegal de 32 bits para onde toda codificação comprimida reservada é expandida.
    constant C_ILLEGAL_WORD : std_logic_vector(31 downto 0) := (others => '1');

end package zca_consts;
