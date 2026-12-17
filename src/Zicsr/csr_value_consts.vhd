-- =============================================================================
-- Constantes de valor e de codificação do banco de CSRs
--
-- Valores fixos do registrador misa e códigos usados pelo csr_file para decidir
-- a operação de escrita (bits [1:0] do funct3 das instruções CSRR*) e o CSR
-- somente leitura (bits [11:10] do endereço).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;

package csr_value_consts is

    -- Campo MXL do misa, nos dois bits mais altos da palavra: 1 para XLEN 32 e 2 para XLEN 64.
    constant MISA_MXL : word_st := std_logic_vector(shift_left(to_unsigned(pick(RV64, 2, 1), XLEN), XLEN - 2));

    -- Posição do bit da letra A no misa
    constant MISA_BIT_A : natural := 0;
    -- Posição do bit da letra B no misa
    constant MISA_BIT_B : natural := 1;
    -- Posição do bit da letra C no misa
    constant MISA_BIT_C : natural := 2;
    -- Posição do bit da letra D no misa
    constant MISA_BIT_D : natural := 3;
    -- Posição do bit da letra E no misa
    constant MISA_BIT_E : natural := 4;
    -- Posição do bit da letra F no misa
    constant MISA_BIT_F : natural := 5;
    -- Posição do bit da letra H no misa
    constant MISA_BIT_H : natural := 7;
    -- Posição do bit da letra I no misa
    constant MISA_BIT_I : natural := 8;
    -- Posição do bit da letra M no misa
    constant MISA_BIT_M : natural := 12;
    -- Posição do bit da letra Q no misa
    constant MISA_BIT_Q : natural := 16;
    -- Posição do bit da letra S no misa
    constant MISA_BIT_S : natural := 18;
    -- Posição do bit da letra U no misa
    constant MISA_BIT_U : natural := 20;
    -- Posição do bit da letra V no misa
    constant MISA_BIT_V : natural := 21;

    -- Monta o misa bit a bit: a base é E ou I, e cada extensão presente liga a sua letra
    function misa_word (rve : boolean) return word_st;

    -- Operação de um acesso a CSR, bits [1:0] do funct3 (2 bits).
    subtype csr_op_st is std_logic_vector(1 downto 0);

    -- Escrita atômica do valor (CSRRW e CSRRWI).
    constant CSR_OP_WRITE : csr_op_st := "01";
    -- Set de bits atômico (CSRRS e CSRRSI).
    constant CSR_OP_SET   : csr_op_st := "10";

    -- Bits [11:10] do endereço que marcam o CSR como somente leitura.
    constant CSR_ADDR_READ_ONLY : std_logic_vector(1 downto 0) := "11";

end package csr_value_consts;

package body csr_value_consts is

    function misa_word (rve : boolean) return word_st is

        -- misa com MXL e os bits das letras presentes
        variable misa : word_st := MISA_MXL;

    begin

        misa(MISA_BIT_E) := to_sl(rve);
        misa(MISA_BIT_I) := to_sl(not rve);
        -- O bit C segue só a Zca porque o núcleo não tem F nem D; com elas, o manual privilegiado exige
        -- também as formas comprimidas de ponto flutuante (Zcf e Zcd).
        -- extensions:begin misa
        misa(MISA_BIT_M) := to_sl(ISA_M);
        misa(MISA_BIT_U) := to_sl(PRIV_U_MODE);
        misa(MISA_BIT_B) := to_sl(CAP_B);
        misa(MISA_BIT_C) := to_sl(ISA_ZCA);
        -- extensions:end misa
        return misa;

    end function misa_word;

end package body csr_value_consts;
