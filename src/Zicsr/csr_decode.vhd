-- =============================================================================
-- Decodificador de instruções da extensão Zicsr e classe SYSTEM
--
-- Reivindica no estágio ID os acessos a CSRs: classe SYSTEM (opcode = OPCODE_SYSTEM) com funct3 diferente de
-- FUNCT3_PRIV e FUNCT3_SYSTEM_RESERVED (CSRRW, CSRRS, CSRRC, CSRRWI, CSRRSI, CSRRCI). O record devolvido diz que a
-- unidade é o banco de CSRs, que a instrução escreve rd e que ela lê rs1 quando funct3(2) vale '0'. As demais
-- instruções SYSTEM são do RV32I (ECALL, EBREAK, MRET, WFI) ou de outra extensão.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.decode_pkg.all;

entity csr_decode is
    port (
        -- Instrução de 32 bits presente no estágio ID.
        i_instr : in    word_st;
        -- O que a instrução faz, se for um acesso a CSR.
        o_dec   : out   decode_t
    );
end entity csr_decode;

architecture rtl of csr_decode is

    -- Alias para o campo opcode (bits [6:0]) da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Alias para o campo funct3 (bits [14:12]) da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);

    -- Indica que a instrução pertence à classe SYSTEM (opcode 1110011).
    signal is_system : std_logic;
    -- Indica que a instrução SYSTEM é uma operação válida de acesso a CSR.
    signal is_csr_op : std_logic;
    -- O acesso a CSR usa o valor de rs1 (as formas com imediato usam o campo rs1 como zimm).
    signal reads_rs1 : std_logic;

begin

    is_system <= '1' when opcode = OPCODE_SYSTEM else '0';

    is_csr_op <= '1' when (is_system = '1' and funct3 /= FUNCT3_PRIV and funct3 /= FUNCT3_SYSTEM_RESERVED) else '0';

    reads_rs1 <= is_csr_op and (not funct3(2));

    o_dec <=
    (
        claim      => is_csr_op,
        unit       => (UNIT_CSR => is_csr_op, others => '0'),
        uses_rd    => is_csr_op,
        uses_rs1   => reads_rs1,
        we_rd      => is_csr_op,
        hint       => '0',
        set_op     => '0',
        op         => (others => '0'),
        set_opcode => '0',
        opcode     => (others => '0'),
        uses_rs2   => '0',
        sel_pc_rs1 => '0',
        hold_rs1   => '0'
    );

end architecture rtl;
