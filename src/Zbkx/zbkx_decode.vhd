-- =============================================================================
-- Decodificador de instruções da extensão Zbkx (permutação por tabela)
--
-- Reivindica xperm4 e xperm8 (opcode OP, funct7 = FUNCT7_XPERM).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.zbkx_consts.all;
use work.decode_pkg.all;

entity zbkx_decode is
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr : in    word_st;
        -- O que a instrução faz, se for da extensão Zbkx.
        o_dec   : out   decode_t
    );
end entity zbkx_decode;

architecture rtl of zbkx_decode is

    -- Alias para o campo opcode (bits [6:0]) da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Alias para o campo funct7 (bits [31:25]) da instrução.
    alias funct7 : funct7_st is i_instr(31 downto 25);
    -- Alias para o campo funct3 (bits [14:12]) da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);

    -- Operação da instrução, zero fora da extensão.
    signal op    : alu_op_st;
    -- A instrução é da extensão.
    signal claim : std_logic;

begin

    op <= (others => '0') when (opcode /= OPCODE_OP or funct7 /= FUNCT7_XPERM) else
          ZBKX_XPERM4 when funct3 = FUNCT3_XPERM4 else
          ZBKX_XPERM8 when funct3 = FUNCT3_XPERM8 else
          (others => '0');

    claim <= '0' when op = "00000" else '1';

    o_dec <= decode_result(claim, UNIT_ZBKX, op, '1');

end architecture rtl;
