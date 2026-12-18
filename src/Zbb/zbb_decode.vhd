-- =============================================================================
-- Decodificador das instruções que são só da extensão Zbb
--
-- Reivindica clz, ctz, cpop, sext.b, sext.h, orc.b, max, maxu, min e minu, e
-- zext.h quando has_zexth é verdadeiro. Com a Zbkb ligada, zext.h é o caso
-- rs2 = x0 de pack e fica com o decodificador da Zbkb (has_zexth falso), que
-- dá o mesmo resultado. As instruções divididas com a Zbkb também são dele.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.zbb_consts.all;
use work.decode_pkg.all;

entity zbb_decode is
    generic (
        -- Reivindica zext.h ('false' quando o decodificador da Zbkb a reivindica como pack).
        has_zexth : boolean := true
    );
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr : in    word_st;
        -- O que a instrução faz, se for da extensão Zbb.
        o_dec   : out   decode_t
    );
end entity zbb_decode;

architecture rtl of zbb_decode is

    -- Alias para o campo opcode (bits [6:0]) da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Alias para o campo funct7 (bits [31:25]) da instrução.
    alias funct7 : funct7_st is i_instr(31 downto 25);
    -- Alias para o campo funct3 (bits [14:12]) da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);
    -- Alias para o campo rs2 (bits [24:20]) da instrução.
    alias rs2    : reg_field_st is i_instr(24 downto 20);

    -- Operação unária de OP-IMM, zero fora dela.
    signal op_unary   : alu_op_st;
    -- Operação de min ou max, zero fora delas.
    signal op_minmax  : alu_op_st;
    -- A instrução é orc.b.
    signal is_orcb    : std_logic;
    -- A instrução é zext.h.
    signal is_zexth   : std_logic;
    -- Operação da instrução, zero fora da extensão.
    signal op         : alu_op_st;
    -- A instrução é da extensão.
    signal claim      : std_logic;
    -- A instrução lê rs2 (as operações de dois operandos).
    signal uses_rs2   : std_logic;

begin

    op_unary <= (others => '0') when (opcode /= OPCODE_OP_IMM or funct7 /= FUNCT7_UNARY or funct3 /= FUNCT3_UNARY) else
                ZBB_CLZ when rs2 = RS2_CLZ else
                ZBB_CTZ when rs2 = RS2_CTZ else
                ZBB_CPOP when rs2 = RS2_CPOP else
                ZBB_SEXTB when rs2 = RS2_SEXTB else
                ZBB_SEXTH when rs2 = RS2_SEXTH else
                (others => '0');

    op_minmax <= (others => '0') when (opcode /= OPCODE_OP or funct7 /= FUNCT7_MINMAX) else
                 ZBB_MIN when funct3 = FUNCT3_MIN else
                 ZBB_MINU when funct3 = FUNCT3_MINU else
                 ZBB_MAX when funct3 = FUNCT3_MAX else
                 ZBB_MAXU when funct3 = FUNCT3_MAXU else
                 (others => '0');

    is_orcb  <= '1' when (opcode = OPCODE_OP_IMM and funct3 = FUNCT3_ORCB and i_instr(31 downto 20) = IMM12_ORCB) else
                '0';
    is_zexth <= '1' when (has_zexth and opcode = OPCODE_OP and funct7 = FUNCT7_ZEXTH and funct3 = FUNCT3_ZEXTH and
                          rs2 = REG_ZERO) else
                '0';

    op <= op_unary or op_minmax or
          (ZBB_ORCB and (alu_op_st'range => is_orcb)) or
          (ZBB_ZEXTH and (alu_op_st'range => is_zexth));

    claim    <= '0' when op = "00000" else '1';
    uses_rs2 <= '0' when op_minmax = "00000" else '1';

    o_dec <= decode_result(claim, UNIT_ZBB, op, uses_rs2);

end architecture rtl;
