-- =============================================================================
-- Decodificador de instruções da extensão Zicond (condicionais zero)
--
-- Identifica no estágio ID as duas instruções R-type da extensão
-- (opcode = OPCODE_OP e funct7 = FUNCT7_ZICOND: czero.eqz com
-- funct3 = FUNCT3_CZERO_EQZ e czero.nez com funct3 = FUNCT3_CZERO_NEZ). As
-- demais combinações de funct3 com esse funct7 não são reivindicadas, e a
-- unidade de controle as trata como ilegais. O record devolvido diz que a
-- unidade é a de condicionais zero, que a operação é ALU_CZERO_EQZ ou
-- ALU_CZERO_NEZ, e que a instrução lê rs1 e rs2 e escreve rd.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.zicond_consts.all;
use work.decode_pkg.all;

entity zicond_decode is
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr : in    word_st;
        -- O que a instrução faz, se for da extensão Zicond.
        o_dec   : out   decode_t
    );
end entity zicond_decode;

architecture rtl of zicond_decode is

    -- Alias para o campo opcode (bits [6:0]) da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Alias para o campo funct7 (bits [31:25]) da instrução.
    alias funct7 : funct7_st is i_instr(31 downto 25);
    -- Alias para o campo funct3 (bits [14:12]) da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);

    -- A instrução é czero.eqz.
    signal is_eqz : std_logic;
    -- A instrução é czero.nez.
    signal is_nez : std_logic;
    -- A instrução é da extensão.
    signal is_czero : std_logic;
    -- Operação da instrução, zero fora da extensão.
    signal op     : alu_op_st;

begin

    is_eqz <= '1' when (opcode = OPCODE_OP and funct7 = FUNCT7_ZICOND and funct3 = FUNCT3_CZERO_EQZ) else '0';
    is_nez <= '1' when (opcode = OPCODE_OP and funct7 = FUNCT7_ZICOND and funct3 = FUNCT3_CZERO_NEZ) else '0';

    is_czero <= is_eqz or is_nez;
    op       <= ALU_CZERO_EQZ when is_eqz = '1' else
                ALU_CZERO_NEZ when is_nez = '1' else
                (others => '0');

    o_dec <=
    (
        claim      => is_czero,
        unit       => (UNIT_ZICOND => is_czero, others => '0'),
        set_op     => is_czero,
        op         => op,
        uses_rd    => is_czero,
        uses_rs1   => is_czero,
        uses_rs2   => is_czero,
        we_rd      => is_czero,
        sel_pc_rs1 => is_czero,
        hint       => '0',
        set_opcode => '0',
        opcode     => (others => '0'),
        hold_rs1   => '0'
    );

end architecture rtl;
