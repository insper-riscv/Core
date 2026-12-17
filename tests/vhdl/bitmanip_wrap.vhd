-- ============================================================================
-- Envoltório de prova da manipulação de bits
-- ============================================================================
-- Liga o decode_hub, o extensor de imediato e o bitmanip_units como o pipeline
-- os liga, sem os registradores: da palavra da instrução e dos valores de rs1
-- e rs2 ao resultado. A netlist Verilog do GHDL não nomeia os campos de um
-- record de porta, então as propriedades formais olham estas portas simples.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.decode_pkg.all;

entity bitmanip_wrap is
    port (
        -- Instrução de 32 bits no estágio ID.
        i_instr    : in    word_st;
        -- Valor de rs1.
        i_rs1      : in    word_st;
        -- Valor de rs2.
        i_rs2      : in    word_st;
        -- Um decodificador de manipulação de bits reivindica a instrução.
        o_claim    : out   std_logic;
        -- A instrução escreve rd.
        o_we_reg   : out   std_logic;
        -- A instrução lê rs2.
        o_uses_rs2 : out   std_logic;
        -- O resultado vem de uma unidade própria e não da ULA.
        o_own_unit : out   std_logic;
        -- Resultado da unidade de manipulação de bits.
        o_result   : out   word_st
    );
end entity bitmanip_wrap;

architecture rtl of bitmanip_wrap is

    -- Record devolvido pelo decodificador mestre.
    signal dec      : decode_t;
    -- Claim de cada decodificador.
    signal claims   : std_logic_vector(11 downto 0);
    -- Seletor do formato de imediato.
    signal ext_op   : ext_imm_op_st;
    -- Imediato estendido.
    signal imm      : word_st;
    -- Resultado das operações rápidas.
    signal fast     : word_st;
    -- Resultado das operações lentas.
    signal slow     : word_st;

begin

    inst_decode_hub : entity work.decode_hub
        port map (
            i_instr       => i_instr,
            o_dec         => dec,
            o_alu_sel_op  => open,
            o_claims      => claims,
            o_ext_imm_op  => ext_op,
            o_sel_pc4_alu => open,
            o_wb_sel      => open,
            o_ext_dmem_op => open,
            o_sel_rs2_imm => open,
            o_we_dmem     => open,
            o_re_dmem     => open,
            o_en_dmem     => open,
            o_funct3      => open
        );

    inst_extender_imm : entity work.extender_imm
        port map (
            i_instr => i_instr(31 downto 7),
            i_op    => ext_op,
            o_imm   => imm
        );

    inst_bitmanip : entity work.bitmanip_units
        port map (
            i_unit    => dec.unit,
            i_op      => dec.op,
            i_opcode  => dec.opcode,
            i_rs1     => i_rs1,
            i_rs2     => i_rs2,
            i_imm     => imm,
            o_fast    => fast,
            o_slow    => slow,
            o_is_slow => open
        );

    o_result <= fast or slow;

    o_claim    <= '0' when claims(11 downto 6) = "000000" else '1';
    o_we_reg   <= dec.we_rd;
    o_uses_rs2 <= dec.uses_rs2;
    o_own_unit <= '0' when (dec.unit and UNIT_WITH_RESULT) = UNIT_NONE else '1';

end architecture rtl;
