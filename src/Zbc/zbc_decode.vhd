-- =============================================================================
-- Decodificador de instruções das extensões Zbc e Zbkc
--
-- Reivindica clmul e clmulh (opcode OP, funct7 = FUNCT7_CLMUL), as duas
-- instruções da Zbkc, e clmulr quando has_clmulr é verdadeiro (Zbc).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.zbc_consts.all;
use work.decode_pkg.all;

entity zbc_decode is
    generic (
        -- Reivindica clmulr, que só a Zbc tem.
        has_clmulr : boolean := true
    );
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr : in    word_st;
        -- O que a instrução faz, se for uma multiplicação sem transporte.
        o_dec   : out   decode_t
    );
end entity zbc_decode;

architecture rtl of zbc_decode is

    -- Alias para o campo opcode (bits [6:0]) da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Alias para o campo funct7 (bits [31:25]) da instrução.
    alias funct7 : funct7_st is i_instr(31 downto 25);
    -- Alias para o campo funct3 (bits [14:12]) da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);

    -- Operação da instrução, zero fora das extensões.
    signal op    : alu_op_st;
    -- A instrução é reivindicada.
    signal claim : std_logic;

begin

    op <= (others => '0') when (opcode /= OPCODE_OP or funct7 /= FUNCT7_CLMUL) else
          ZBC_CLMUL when funct3 = FUNCT3_CLMUL else
          ZBC_CLMULR when (has_clmulr and funct3 = FUNCT3_CLMULR) else
          ZBC_CLMULH when funct3 = FUNCT3_CLMULH else
          (others => '0');

    claim <= '0' when op = "00000" else '1';

    o_dec <= decode_result(claim, UNIT_ZBC, op, '1');

end architecture rtl;
