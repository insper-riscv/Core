-- =============================================================================
-- Decodificador de instruções da extensão Zba (geração de endereços)
--
-- Reivindica sh1add, sh2add e sh3add (opcode = OPCODE_OP, funct7 =
-- FUNCT7_SHADD e funct3 igual a 010, 100 ou 110). O record devolvido diz que a
-- unidade é a Zba e que a instrução lê rs1 e rs2 e escreve rd.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.zba_consts.all;
use work.decode_pkg.all;

entity zba_decode is
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr : in    word_st;
        -- O que a instrução faz, se for da extensão Zba.
        o_dec   : out   decode_t
    );
end entity zba_decode;

architecture rtl of zba_decode is

    -- Alias para o campo opcode (bits [6:0]) da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Alias para o campo funct7 (bits [31:25]) da instrução.
    alias funct7 : funct7_st is i_instr(31 downto 25);
    -- Alias para o campo funct3 (bits [14:12]) da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);

    -- A instrução é da extensão.
    signal claim : std_logic;
    -- Operação da instrução.
    signal op    : alu_op_st;

begin

    op <= ZBA_SH1ADD when funct3 = FUNCT3_SH1ADD else
          ZBA_SH2ADD when funct3 = FUNCT3_SH2ADD else
          ZBA_SH3ADD when funct3 = FUNCT3_SH3ADD else
          (others => '0');

    claim <= '1' when (opcode = OPCODE_OP and funct7 = FUNCT7_SHADD and op /= "00000") else '0';

    o_dec <= decode_result(claim, UNIT_ZBA, op, '1');

end architecture rtl;
