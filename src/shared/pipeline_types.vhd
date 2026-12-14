-- =============================================================================
-- Subtipos comuns de barramentos do pipeline RV32IM
--
-- Centraliza as larguras de campos da instrução, códigos de operação da
-- ULA/extensores, seletores de write-back e máscaras de bytes utilizadas entre
-- os estágios do pipeline. A palavra de dados (word_st) vem do config_pkg.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;

package pipeline_types is

    -- Campo opcode da instrução RISC-V (bits [6:0], 7 bits).
    subtype opcode_st is std_logic_vector(6 downto 0);

    -- Campo funct3 da instrução RISC-V (bits [14:12], 3 bits).
    subtype funct3_st is std_logic_vector(2 downto 0);

    -- Campo funct7 da instrução RISC-V (bits [31:25], 7 bits).
    subtype funct7_st is std_logic_vector(6 downto 0);

    -- Campo de registrador da instrução (rd, rs1 e rs2, bits [11:7], [19:15] e [24:20], sempre 5 bits), que é
    -- codificação e não índice: na base E o bit 4 serve para detectar a instrução ilegal, e o campo rs1 é também o
    -- imediato de 5 bits dos CSRs. O índice no banco de registradores é reg_st, de REG_BITS bits.
    subtype reg_field_st is std_logic_vector(4 downto 0);

    -- Campo de registrador x0 da instrução (sempre zero).
    constant REG_ZERO : reg_field_st := (others => '0');

    -- Índice do registrador arquitetural x0 no banco (sempre zero), de REG_BITS bits.
    constant REG_IDX_ZERO : reg_st := (others => '0');

    -- Código de operação da ULA (5 bits).
    subtype alu_op_st is std_logic_vector(4 downto 0);

    -- Seleção one-hot do resultado de dados da ULA (8 bits), decodificada no estágio ID a partir de alu_op_st.
    subtype alu_sel_st is std_logic_vector(7 downto 0);

    -- Seletor de formato do extensor de imediato (3 bits).
    subtype ext_imm_op_st is std_logic_vector(2 downto 0);

    -- Seletor de modo de extensão de leitura da memória de dados (3 bits).
    subtype ext_dmem_op_st is std_logic_vector(2 downto 0);

    -- Seletor de fonte para escrita no estágio WB (1 bit: 0 = resultado de EX, 1 = dado lido da memória).
    subtype wb_sel_st is std_logic_vector(0 downto 0);

    -- Seletor de fonte do próximo valor de PC no estágio IF (2 bits).
    subtype pc_src_st is std_logic_vector(1 downto 0);

    -- Máscara de habilitação de escrita por byte (4 bits).
    subtype byte_mask_st is std_logic_vector(3 downto 0);

end package pipeline_types;
