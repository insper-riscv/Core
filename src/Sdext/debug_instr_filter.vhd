-- =============================================================================
-- Filtro das instruções entregues pelo Debug Module
--
-- Classifica a palavra que o Debug Module oferece no modo de depuração. EBREAK
-- e DRET não entram no pipeline. São trocadas pela palavra zero, que é
-- ilegal, as instruções que a especificação deixa tratar como ilegais no modo
-- de depuração (desvios, saltos, AUIPC, MRET e MNRET) e toda codificação de 16
-- bits. As demais passam como chegaram.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.trap_consts.all;
use work.sdext_pkg.all;

entity debug_instr_filter is
    port (
        -- Instrução de 32 bits oferecida pelo Debug Module.
        i_instr  : in    std_logic_vector(31 downto 0);
        -- Instrução a carregar em IF/ID.
        o_instr  : out   std_logic_vector(31 downto 0);
        -- A instrução é DRET.
        o_dret   : out   std_logic;
        -- A instrução é EBREAK.
        o_ebreak : out   std_logic
    );
end entity debug_instr_filter;

architecture rtl of debug_instr_filter is

    -- Campo opcode da instrução.
    alias opcode : opcode_st is i_instr(6 downto 0);
    -- Campo funct3 da instrução.
    alias funct3 : funct3_st is i_instr(14 downto 12);
    -- Campo funct12 da instrução.
    alias funct12 : std_logic_vector(11 downto 0) is i_instr(31 downto 20);

    -- A instrução transfere o controle ou lê o PC.
    signal uses_pc  : std_logic;
    -- A instrução é um retorno de trap.
    signal is_xret  : std_logic;
    -- A instrução é rejeitada.
    signal rejected : std_logic;

begin

    uses_pc <= '1' when (opcode = OPCODE_BRANCH or opcode = OPCODE_JAL or opcode = OPCODE_JALR or
                            opcode = OPCODE_AUIPC) else
               '0';

    is_xret <= '1' when (opcode = OPCODE_SYSTEM and funct3 = FUNCT3_PRIV and
                            (funct12 = IMM12_MRET or funct12 = IMM12_MNRET)) else
               '0';

    rejected <= '1' when (uses_pc = '1' or is_xret = '1' or i_instr(1 downto 0) /= "11") else '0';

    o_instr  <= (others => '0') when rejected = '1' else i_instr;
    o_dret   <= '1' when i_instr = DBG_INSTR_DRET else '0';
    o_ebreak <= '1' when i_instr = DBG_INSTR_EBREAK else '0';

end architecture rtl;
