-- =============================================================================
-- Decodificador de instruções da extensão M (Multiplicação e Divisão Inteira)
--
-- Identifica no estágio ID as instruções R-type pertencentes à extensão M
-- (opcode = OPCODE_OP e funct7 = FUNCT7_MULDIV: MUL, MULH, MULHSU, MULHU,
-- DIV, DIVU, REM, REMU). Com ISA_M falso (extensão Zmmul) só as quatro
-- multiplicações (funct3(2) = '0') são reivindicadas; DIV, DIVU, REM e REMU
-- ficam sem dono e, sem outro decodificador que as reivindique, são ilegais. O record devolvido diz que a
-- unidade é a de multiplicação e divisão, que a instrução lê rs1 e rs2 e escreve rd, e que o operando A é rs1.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct7_consts.all;
use work.decode_pkg.all;

entity m_decode is
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr : in    word_st;
        -- O que a instrução faz, se for da extensão M.
        o_dec   : out   decode_t
    );
end entity m_decode;

architecture rtl of m_decode is

    -- Alias para o campo opcode (bits [6:0]) da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Alias para o campo funct7 (bits [31:25]) da instrução.
    alias funct7 : funct7_st is i_instr(31 downto 25);
    -- Alias para o campo funct3 (bits [14:12]) da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);

    -- Sinal interno que indica reivindicação da instrução pela extensão M.
    signal is_m_instr        : std_logic;
    -- Indica que o funct3 está entre os que esta configuração implementa (multiplicações sempre; divisões só com
    -- ISA_M).
    signal is_claimed_funct3 : std_logic;

begin

    is_claimed_funct3 <= '1' when (ISA_M or funct3(2) = '0') else '0';

    is_m_instr <= '1' when (opcode = OPCODE_OP and funct7 = FUNCT7_MULDIV and is_claimed_funct3 = '1') else '0';

    o_dec <=
    (
        claim      => is_m_instr,
        unit       => (UNIT_MULDIV => is_m_instr, others => '0'),
        uses_rd    => is_m_instr,
        uses_rs1   => is_m_instr,
        uses_rs2   => is_m_instr,
        we_rd      => is_m_instr,
        sel_pc_rs1 => is_m_instr,
        hint       => '0',
        set_op     => '0',
        op         => (others => '0'),
        set_opcode => '0',
        opcode     => (others => '0'),
        hold_rs1   => '0'
    );

end architecture rtl;
