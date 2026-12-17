-- =============================================================================
-- Descompressor das instruções de 16 bits (Zca, Zcb e Zcmop)
--
-- Converte uma instrução comprimida na instrução de 32 bits equivalente, antes
-- do decodificador mestre. Uma palavra com os bits [1:0] em "11" passa sem
-- mudança; qualquer outra é uma instrução de 16 bits nos bits [15:0], e os
-- bits [31:16] são ignorados. Uma codificação reservada, ou de uma extensão
-- desligada, vira a palavra ilegal C_ILLEGAL_WORD, que nenhum decodificador
-- reivindica.
--
-- As formas do Zcb que dependem de outra extensão seguem as constantes dela:
-- c.mul exige Zmmul, c.sext.b, c.zext.h e c.sext.h exigem Zbb. c.mop.n (Zcmop)
-- não escreve registrador e vira addi x0, x0, 0. As dicas (hints) expandem para
-- a instrução equivalente, que não tem efeito.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.funct7_consts.all;
use work.trap_consts.all;
use work.zca_consts.all;

entity zc_decompressor is
    generic (
        -- Formas do Zcb presentes.
        has_zcb   : boolean := ISA_ZCB;
        -- Formas c.mop.n (Zcmop) presentes.
        has_zcmop : boolean := ISA_ZCMOP;
        -- c.mul presente entre as formas do Zcb (exige Zmmul).
        has_mul   : boolean := ISA_ZMMUL;
        -- c.sext.b, c.zext.h e c.sext.h presentes entre as formas do Zcb (exigem Zbb).
        has_zbb   : boolean := ISA_ZBB
    );
    port (
        -- Palavra de instrução vinda da busca: a instrução de 16 bits nos bits [15:0], ou a de 32 bits inteira.
        i_instr      : in    word_st;
        -- Instrução de 32 bits entregue ao decodificador.
        o_instr      : out   word_st;
        -- A instrução de entrada é de 16 bits ('1').
        o_compressed : out   std_logic
    );
end entity zc_decompressor;

architecture rtl of zc_decompressor is

    -- Instrução de 16 bits em avaliação.
    signal c : std_logic_vector(15 downto 0);
    -- Instrução de 32 bits equivalente à de 16 bits.
    signal expanded : std_logic_vector(31 downto 0);

    -- Monta uma instrução do formato R.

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

    -- Monta uma instrução do formato I.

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

    -- Monta uma instrução do formato S.

    function enc_s (
        imm    : std_logic_vector(11 downto 0);
        rs2    : reg_field_st;
        rs1    : reg_field_st;
        funct3 : funct3_st
    ) return std_logic_vector is
    begin

        return imm(11 downto 5) & rs2 & rs1 & funct3 & imm(4 downto 0) & OPCODE_STORE;

    end function enc_s;

    -- Monta um desvio condicional (formato B) com o deslocamento de 13 bits, de bit 0 zero.

    function enc_b (
        imm    : std_logic_vector(12 downto 0);
        rs1    : reg_field_st;
        funct3 : funct3_st
    ) return std_logic_vector is
    begin

        return imm(12) & imm(10 downto 5) & REG_ZERO & rs1 & funct3 & imm(4 downto 1) & imm(11) & OPCODE_BRANCH;

    end function enc_b;

    -- Monta um JAL (formato J) com o deslocamento de 21 bits, de bit 0 zero.

    function enc_j (
        imm : std_logic_vector(20 downto 0);
        rd  : reg_field_st
    ) return std_logic_vector is
    begin

        return imm(20) & imm(10 downto 1) & imm(11) & imm(19 downto 12) & rd & OPCODE_JAL;

    end function enc_j;

begin

    c <= i_instr(15 downto 0);

    proc_expand_proc : process (c) is

        -- Campo rd ou rs1 de 5 bits (bits [11:7]).
        variable v_rd     : reg_field_st;
        -- Campo rs2 de 5 bits (bits [6:2]).
        variable v_rs2    : reg_field_st;
        -- Registrador rs1' (bits [9:7], x8 a x15).
        variable v_rs1_s  : reg_field_st;
        -- Registrador rd' ou rs2' (bits [4:2], x8 a x15).
        variable v_rs2_s  : reg_field_st;
        -- Imediato de 6 bits das formas CI, estendido com sinal.
        variable v_imm6   : std_logic_vector(11 downto 0);
        -- Deslocamento de c.lw e c.sw, sem sinal.
        variable v_lw     : std_logic_vector(11 downto 0);
        -- Deslocamento de c.lwsp, sem sinal.
        variable v_lwsp   : std_logic_vector(11 downto 0);
        -- Deslocamento de c.swsp, sem sinal.
        variable v_swsp   : std_logic_vector(11 downto 0);
        -- Imediato de c.addi4spn, sem sinal.
        variable v_spn    : std_logic_vector(11 downto 0);
        -- Imediato de c.addi16sp, com sinal.
        variable v_sp16   : std_logic_vector(11 downto 0);
        -- Deslocamento de byte das formas Zcb.
        variable v_byte   : std_logic_vector(11 downto 0);
        -- Deslocamento de meia palavra das formas Zcb.
        variable v_half   : std_logic_vector(11 downto 0);
        -- Deslocamento de c.j e c.jal, com sinal.
        variable v_jimm   : std_logic_vector(20 downto 0);
        -- Deslocamento de c.beqz e c.bnez, com sinal.
        variable v_bimm   : std_logic_vector(12 downto 0);
        -- Instrução resultante.
        variable v_out    : std_logic_vector(31 downto 0);

    begin

        v_rd    := c(11 downto 7);
        v_rs2   := c(6 downto 2);
        v_rs1_s := "01" & c(9 downto 7);
        v_rs2_s := "01" & c(4 downto 2);
        v_imm6  := (11 downto 5 => c(12)) & c(6 downto 2);
        v_lw    := "00000" & c(5) & c(12 downto 10) & c(6) & "00";
        v_lwsp  := "0000" & c(3 downto 2) & c(12) & c(6 downto 4) & "00";
        v_swsp  := "0000" & c(8 downto 7) & c(12 downto 9) & "00";
        v_spn   := "00" & c(10 downto 7) & c(12 downto 11) & c(5) & c(6) & "00";
        v_sp16  := (11 downto 9 => c(12)) & c(4 downto 3) & c(5) & c(2) & c(6) & "0000";
        v_byte  := "0000000000" & c(5) & c(6);
        v_half  := "0000000000" & c(5) & '0';
        v_jimm  := (20 downto 11 => c(12)) & c(8) & c(10 downto 9) & c(6) & c(7) & c(2) & c(11) & c(5 downto 3) & '0';
        v_bimm  := (12 downto 8 => c(12)) & c(6 downto 5) & c(2) & c(11 downto 10) & c(4 downto 3) & '0';

        v_out := C_ILLEGAL_WORD;

        case c(1 downto 0) is

            when C_QUADRANT_0 =>

                case c(15 downto 13) is

                    when C_FUNCT3_000 =>

                        -- c.addi4spn; o imediato zero é reservado (inclui a palavra toda em zero)
                        if v_spn /= x"000" then
                            v_out := enc_i(v_spn, C_REG_SP, FUNCT3_ADDI, v_rs2_s, OPCODE_OP_IMM);
                        end if;

                    when C_FUNCT3_010 =>

                        v_out := enc_i(v_lw, v_rs1_s, FUNCT3_LW, v_rs2_s, OPCODE_LOAD);

                    when C_FUNCT3_110 =>

                        v_out := enc_s(v_lw, v_rs2_s, v_rs1_s, FUNCT3_SW);

                    when C_FUNCT3_100 =>

                        if has_zcb then
                            if c(12 downto 10) = C_ZCB_LBU then
                                v_out := enc_i(v_byte, v_rs1_s, FUNCT3_LBU, v_rs2_s, OPCODE_LOAD);
                            elsif c(12 downto 10) = C_ZCB_LH and c(6) = '0' then
                                v_out := enc_i(v_half, v_rs1_s, FUNCT3_LHU, v_rs2_s, OPCODE_LOAD);
                            elsif c(12 downto 10) = C_ZCB_LH then
                                v_out := enc_i(v_half, v_rs1_s, FUNCT3_LH, v_rs2_s, OPCODE_LOAD);
                            elsif c(12 downto 10) = C_ZCB_SB then
                                v_out := enc_s(v_byte, v_rs2_s, v_rs1_s, FUNCT3_SB);
                            elsif c(12 downto 10) = C_ZCB_SH and c(6) = '0' then
                                v_out := enc_s(v_half, v_rs2_s, v_rs1_s, FUNCT3_SH);
                            end if;
                        end if;

                    when others =>

                        null;

                end case;

            when C_QUADRANT_1 =>

                case c(15 downto 13) is

                    when C_FUNCT3_000 =>

                        v_out := enc_i(v_imm6, v_rd, FUNCT3_ADDI, v_rd, OPCODE_OP_IMM);

                    when C_FUNCT3_001 =>

                        v_out := enc_j(v_jimm, C_REG_RA);

                    when C_FUNCT3_010 =>

                        v_out := enc_i(v_imm6, REG_ZERO, FUNCT3_ADDI, v_rd, OPCODE_OP_IMM);

                    when C_FUNCT3_011 =>

                        if v_rd = C_REG_SP then
                            -- c.addi16sp; o imediato zero é reservado
                            if v_sp16 /= x"000" then
                                v_out := enc_i(v_sp16, C_REG_SP, FUNCT3_ADDI, C_REG_SP, OPCODE_OP_IMM);
                            end if;
                        elsif c(12) = '0' and v_rs2 = REG_ZERO then
                            -- c.lui com imediato zero é reservado, menos as formas c.mop.n (rd ímpar até x15)
                            if has_zcmop and c(11) = '0' and c(7) = '1' then
                                v_out := enc_i(x"000", REG_ZERO, FUNCT3_ADDI, REG_ZERO, OPCODE_OP_IMM);
                            end if;
                        else
                            v_out := (31 downto 17 => c(12)) & c(6 downto 2) & v_rd & OPCODE_LUI;
                        end if;

                    when C_FUNCT3_100 =>

                        case c(11 downto 10) is

                            when C_ALU_SRLI =>

                                -- no RV32 o bit 5 do deslocamento é reservado
                                if c(12) = '0' then
                                    v_out := enc_r(FUNCT7_SRLI, v_rs2, v_rs1_s, FUNCT3_SRLI_SRAI, v_rs1_s,
                                                   OPCODE_OP_IMM);
                                end if;

                            when C_ALU_SRAI =>

                                if c(12) = '0' then
                                    v_out := enc_r(FUNCT7_SRAI, v_rs2, v_rs1_s, FUNCT3_SRLI_SRAI, v_rs1_s,
                                                   OPCODE_OP_IMM);
                                end if;

                            when C_ALU_ANDI =>

                                v_out := enc_i(v_imm6, v_rs1_s, FUNCT3_ANDI, v_rs1_s, OPCODE_OP_IMM);

                            when others =>

                                if c(12) = '0' then
                                    if c(6 downto 5) = C_ALU_SUB then
                                        v_out := enc_r(FUNCT7_SUB, v_rs2_s, v_rs1_s, FUNCT3_ADD_SUB, v_rs1_s,
                                                       OPCODE_OP);
                                    elsif c(6 downto 5) = C_ALU_XOR then
                                        v_out := enc_r(FUNCT7_DEFAULT, v_rs2_s, v_rs1_s, FUNCT3_XOR, v_rs1_s,
                                                       OPCODE_OP);
                                    elsif c(6 downto 5) = C_ALU_OR then
                                        v_out := enc_r(FUNCT7_DEFAULT, v_rs2_s, v_rs1_s, FUNCT3_OR, v_rs1_s,
                                                       OPCODE_OP);
                                    else
                                        v_out := enc_r(FUNCT7_DEFAULT, v_rs2_s, v_rs1_s, FUNCT3_AND, v_rs1_s,
                                                       OPCODE_OP);
                                    end if;
                                elsif c(6 downto 5) = C_ALU_SUB_MUL then
                                    if has_zcb and has_mul then
                                        v_out := enc_r(FUNCT7_MULDIV, v_rs2_s, v_rs1_s, FUNCT3_MUL, v_rs1_s,
                                                       OPCODE_OP);
                                    end if;
                                elsif c(6 downto 5) = C_ALU_UNARY and has_zcb then
                                    if c(4 downto 2) = C_UNARY_ZEXT_B then
                                        v_out := enc_i(x"0FF", v_rs1_s, FUNCT3_ANDI, v_rs1_s, OPCODE_OP_IMM);
                                    elsif c(4 downto 2) = C_UNARY_NOT then
                                        v_out := enc_i(x"FFF", v_rs1_s, FUNCT3_XORI, v_rs1_s, OPCODE_OP_IMM);
                                    elsif has_zbb and c(4 downto 2) = C_UNARY_SEXT_B then
                                        v_out := enc_r(C_FUNCT7_SEXT, C_RS2_SEXT_B, v_rs1_s, FUNCT3_SLLI, v_rs1_s,
                                                       OPCODE_OP_IMM);
                                    elsif has_zbb and c(4 downto 2) = C_UNARY_SEXT_H then
                                        v_out := enc_r(C_FUNCT7_SEXT, C_RS2_SEXT_H, v_rs1_s, FUNCT3_SLLI, v_rs1_s,
                                                       OPCODE_OP_IMM);
                                    elsif has_zbb and c(4 downto 2) = C_UNARY_ZEXT_H then
                                        v_out := enc_r(C_FUNCT7_ZEXT_H, REG_ZERO, v_rs1_s, FUNCT3_XOR, v_rs1_s,
                                                       OPCODE_OP);
                                    end if;
                                end if;

                        end case;

                    when C_FUNCT3_101 =>

                        v_out := enc_j(v_jimm, REG_ZERO);

                    when C_FUNCT3_110 =>

                        v_out := enc_b(v_bimm, v_rs1_s, FUNCT3_BEQ);

                    when others =>

                        v_out := enc_b(v_bimm, v_rs1_s, FUNCT3_BNE);

                end case;

            when C_QUADRANT_2 =>

                case c(15 downto 13) is

                    when C_FUNCT3_000 =>

                        if c(12) = '0' then
                            v_out := enc_r(FUNCT7_SLLI, v_rs2, v_rd, FUNCT3_SLLI, v_rd, OPCODE_OP_IMM);
                        end if;

                    when C_FUNCT3_010 =>

                        -- c.lwsp com rd x0 é reservado
                        if v_rd /= REG_ZERO then
                            v_out := enc_i(v_lwsp, C_REG_SP, FUNCT3_LW, v_rd, OPCODE_LOAD);
                        end if;

                    when C_FUNCT3_100 =>

                        if v_rs2 /= REG_ZERO then
                            if c(12) = '0' then
                                v_out := enc_r(FUNCT7_DEFAULT, v_rs2, REG_ZERO, FUNCT3_ADD_SUB, v_rd, OPCODE_OP);
                            else
                                v_out := enc_r(FUNCT7_DEFAULT, v_rs2, v_rd, FUNCT3_ADD_SUB, v_rd, OPCODE_OP);
                            end if;
                        elsif v_rd /= REG_ZERO then
                            if c(12) = '0' then
                                v_out := enc_i(x"000", v_rd, FUNCT3_JALR, REG_ZERO, OPCODE_JALR);
                            else
                                v_out := enc_i(x"000", v_rd, FUNCT3_JALR, C_REG_RA, OPCODE_JALR);
                            end if;
                        elsif c(12) = '1' then
                            v_out := enc_i(IMM12_EBREAK, REG_ZERO, FUNCT3_PRIV, REG_ZERO, OPCODE_SYSTEM);
                        end if;

                    when C_FUNCT3_110 =>

                        v_out := enc_s(v_swsp, v_rs2, C_REG_SP, FUNCT3_SW);

                    when others =>

                        null;

                end case;

            when others =>

                null;

        end case;

        expanded <= v_out;

    end process proc_expand_proc;

    o_compressed <= '0' when i_instr(1 downto 0) = OPCODE_LOW_BITS else '1';
    o_instr      <= i_instr when i_instr(1 downto 0) = OPCODE_LOW_BITS else expanded;

end architecture rtl;
