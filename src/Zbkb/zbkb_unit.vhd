-- =============================================================================
-- Unidade de execução da Zbkb e das instruções que a Zbb divide com ela
--
-- Calcula combinacionalmente, com latência que não depende do dado:
--   andn, orn, xnor : operação lógica com rs2 negado
--   rol, ror, rori  : rotação pelos log2(XLEN) bits baixos de i_b
--   rev8, brev8     : inversão da ordem dos bytes e dos bits de cada byte
--   pack, packh     : junta as metades baixas, ou os bytes baixos, de rs1 e rs2
--   zip, unzip      : intercala e separa os bits das duas metades
-- Com has_zbkb falso só as operações divididas com a Zbb são geradas.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.utils_pkg.all;
use work.zbkb_consts.all;

entity zbkb_unit is
    generic (
        -- Gera brev8, pack, packh, zip e unzip.
        has_zbkb : boolean := true
    );
    port (
        -- Código de operação da instrução em EX (alu_op_st).
        i_op     : in    alu_op_st;
        -- Valor de rs1, com o adiantamento já aplicado.
        i_a      : in    word_st;
        -- Valor de rs2, ou o campo rs2 da instrução nas formas com imediato.
        i_b      : in    word_st;
        -- Resultado da instrução.
        o_result : out   word_st
    );
end entity zbkb_unit;

architecture rtl of zbkb_unit is

    -- Quantidade de rotação, os log2(XLEN) bits baixos de i_b.
    signal amount  : natural range 0 to XLEN - 1;
    -- rs1 rodado à esquerda.
    signal rol_res : word_st;
    -- rs1 rodado à direita.
    signal ror_res : word_st;
    -- rs1 com a ordem dos bytes invertida.
    signal rev8    : word_st;
    -- Resultado das operações divididas com a Zbb.
    signal shared_res : word_st;
    -- Resultado das operações que são só da Zbkb, zero sem ela.
    signal only_res : word_st;

begin

    amount  <= to_integer(unsigned(i_b(log2_exact(XLEN) - 1 downto 0)));
    rol_res <= std_logic_vector(rotate_left(unsigned(i_a), amount));
    ror_res <= std_logic_vector(rotate_right(unsigned(i_a), amount));

    gen_rev8 : for i in 0 to (XLEN / 8) - 1 generate
        rev8((8 * i) + 7 downto 8 * i) <= i_a(XLEN - (8 * i) - 1 downto XLEN - (8 * i) - 8);
    end generate gen_rev8;

    with i_op select shared_res <=
        i_a and (not i_b) when ZBKB_ANDN,
        i_a or (not i_b) when ZBKB_ORN,
        i_a xnor i_b when ZBKB_XNOR,
        rol_res when ZBKB_ROL,
        ror_res when ZBKB_ROR,
        rev8 when ZBKB_REV8,
        (others => '0') when others;

    gen_zbkb : if has_zbkb generate
        -- rs1 com os bits de cada byte em ordem invertida.
        signal brev8 : word_st;
        -- Bits das duas metades de rs1 intercalados.
        signal zip   : word_st;
        -- Bits pares de rs1 na metade baixa e ímpares na alta.
        signal unzip : word_st;
    begin

        gen_brev8 : for i in 0 to (XLEN / 8) - 1 generate
            brev8((8 * i) + 7 downto 8 * i) <= reverse_vector(i_a((8 * i) + 7 downto 8 * i));
        end generate gen_brev8;

        gen_zip : for i in 0 to (XLEN / 2) - 1 generate
            zip(2 * i)             <= i_a(i);
            zip((2 * i) + 1)       <= i_a(i + (XLEN / 2));
            unzip(i)               <= i_a(2 * i);
            unzip(i + (XLEN / 2))  <= i_a((2 * i) + 1);
        end generate gen_zip;

        with i_op select only_res <=
            brev8 when ZBKB_BREV8,
            i_b((XLEN / 2) - 1 downto 0) & i_a((XLEN / 2) - 1 downto 0) when ZBKB_PACK,
            (XLEN - 1 downto 16 => '0') & i_b(7 downto 0) & i_a(7 downto 0) when ZBKB_PACKH,
            zip when ZBKB_ZIP,
            unzip when ZBKB_UNZIP,
            (others => '0') when others;

    else generate
        only_res <= (others => '0');
    end generate gen_zbkb;

    o_result <= shared_res or only_res;

end architecture rtl;
