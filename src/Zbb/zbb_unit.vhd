-- =============================================================================
-- Unidade de execução das instruções que são só da extensão Zbb
--
-- Calcula combinacionalmente, com latência que não depende do dado:
--   clz, ctz  : contagem de zeros em árvore de log2(XLEN) níveis; o ctz usa
--               uma segunda árvore sobre os bits de rs1 em ordem invertida,
--               em paralelo, para o código de operação só escolher o resultado
--   cpop      : contagem de uns em árvore de somadores
--   sext.b, sext.h, zext.h e orc.b : escolha de bits
--   min, max  : um comparador com sinal e um sem, em paralelo; o código de
--               operação escolhe o resultado
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.utils_pkg.all;
use work.zbb_consts.all;

entity zbb_unit is
    port (
        -- Código de operação da instrução em EX (alu_op_st).
        i_op     : in    alu_op_st;
        -- Valor de rs1, com o adiantamento já aplicado.
        i_a      : in    word_st;
        -- Valor de rs2, com o adiantamento já aplicado.
        i_b      : in    word_st;
        -- Resultado de sext.b, sext.h, zext.h, orc.b, min, minu, max e maxu, zero nas demais.
        o_fast   : out   word_st;
        -- Resultado de clz, ctz e cpop, zero nas demais (caminho longo, que o bitmanip_ex registra).
        o_slow   : out   word_st
    );
end entity zbb_unit;

architecture rtl of zbb_unit is

    -- Níveis das árvores de contagem.
    constant LEVELS : natural := log2_exact(XLEN);

    -- Conta os zeros à esquerda de v; uma palavra toda zero dá XLEN. Cada nível junta pares de blocos: o bloco é
    -- todo zero quando as duas metades são, e a contagem é a da metade alta, ou a largura dela mais a da baixa.

    function count_leading_zeros (v : word_st) return natural is

        -- Um bit por bloco: o bloco inteiro é zero.
        variable empty : std_logic_vector(XLEN - 1 downto 0);
        -- Contagem de zeros à esquerda de cada bloco.
        variable count : integer_vector(XLEN - 1 downto 0);
        -- Largura em bits de cada metade do nível atual.
        variable half  : natural;

    begin

        for i in 0 to XLEN - 1 loop
            empty(i) := not v(i);
            count(i) := 0;
        end loop;

        half := 1;

        for level in 1 to LEVELS loop

            for i in 0 to (XLEN / (2 * half)) - 1 loop
                if empty((2 * i) + 1) = '0' then
                    count(i) := count((2 * i) + 1);
                elsif empty(2 * i) = '0' then
                    count(i) := half + count(2 * i);
                else
                    count(i) := 0;
                end if;
                empty(i) := empty((2 * i) + 1) and empty(2 * i);
            end loop;

            half := 2 * half;

        end loop;

        if empty(0) = '1' then
            return XLEN;
        end if;

        return count(0);

    end function count_leading_zeros;

    -- Conta os bits em '1' de v somando aos pares, nível a nível.

    function count_ones (v : word_st) return natural is

        -- Somas parciais de cada bloco.
        variable sum : integer_vector(XLEN - 1 downto 0);

    begin

        for i in 0 to XLEN - 1 loop
            sum(i) := 0;
            if v(i) = '1' then
                sum(i) := 1;
            end if;
        end loop;

        for level in 1 to LEVELS loop

            for i in 0 to (XLEN / (2 ** level)) - 1 loop
                sum(i) := sum(2 * i) + sum((2 * i) + 1);
            end loop;

        end loop;

        return sum(0);

    end function count_ones;

    -- Zeros à esquerda de rs1 (clz).
    signal lead_zeros  : word_st;
    -- Zeros à direita de rs1 (ctz), os à esquerda de rs1 com os bits em ordem invertida.
    signal trail_zeros : word_st;
    -- Bits em um de rs1.
    signal ones     : word_st;
    -- Cada byte de rs1 vale 0xFF quando tem algum bit em um.
    signal orcb     : word_st;
    -- A comparação é com sinal (min e max).
    signal cmp_sign : std_logic;
    -- rs1 é menor que rs2, com sinal.
    signal lt_signed   : std_logic;
    -- rs1 é menor que rs2, sem sinal.
    signal lt_unsigned : std_logic;
    -- rs1 é menor que rs2, na comparação que a operação pede.
    signal lt       : std_logic;
    -- A operação é de mínimo.
    signal is_min   : std_logic;
    -- Menor ou maior dos dois operandos.
    signal minmax   : word_st;

begin

    lead_zeros  <= std_logic_vector(to_unsigned(count_leading_zeros(i_a), XLEN));
    trail_zeros <= std_logic_vector(to_unsigned(count_leading_zeros(reverse_vector(i_a)), XLEN));
    ones     <= std_logic_vector(to_unsigned(count_ones(i_a), XLEN));

    gen_orcb : for i in 0 to (XLEN / 8) - 1 generate
        orcb((8 * i) + 7 downto 8 * i) <= (others => '0') when i_a((8 * i) + 7 downto 8 * i) = x"00" else
                                          (others => '1');
    end generate gen_orcb;

    cmp_sign <= '1' when (i_op = ZBB_MIN or i_op = ZBB_MAX) else '0';
    lt_signed   <= '1' when signed(i_a) < signed(i_b) else '0';
    lt_unsigned <= '1' when unsigned(i_a) < unsigned(i_b) else '0';
    lt          <= lt_signed when cmp_sign = '1' else lt_unsigned;
    is_min   <= '1' when (i_op = ZBB_MIN or i_op = ZBB_MINU) else '0';
    minmax   <= i_a when lt = is_min else i_b;

    with i_op select o_slow <=
        lead_zeros when ZBB_CLZ,
        trail_zeros when ZBB_CTZ,
        ones when ZBB_CPOP,
        (others => '0') when others;

    with i_op select o_fast <=
        (XLEN - 1 downto 8 => i_a(7)) & i_a(7 downto 0) when ZBB_SEXTB,
        (XLEN - 1 downto 16 => i_a(15)) & i_a(15 downto 0) when ZBB_SEXTH,
        (XLEN - 1 downto 16 => '0') & i_a(15 downto 0) when ZBB_ZEXTH,
        orcb when ZBB_ORCB,
        minmax when ZBB_MIN | ZBB_MINU | ZBB_MAX | ZBB_MAXU,
        (others => '0') when others;

end architecture rtl;
