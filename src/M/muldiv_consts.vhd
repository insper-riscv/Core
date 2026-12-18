-- =============================================================================
-- Constantes e funções comuns da multiplicação e divisão
--
-- Sinal de cada operando das multiplicações, usado pelo multdiv para estender os
-- operandos em um bit e pelo registro de fusão, e a recodificação Booth usada
-- pelo multiplicador iterativo e pelos produtos parciais do multiplicador em árvore.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.pipeline_types.all;
use work.funct3_consts.all;

package muldiv_consts is

    -- Seleção de um dígito Booth: bit 2 nega, bit 1 escolhe 2M e bit 0 escolhe M.
    subtype booth_sel_st is std_logic_vector(2 downto 0);

    -- Posição, na seleção Booth, do bit que nega a parcela.
    constant BOOTH_NEG : natural := 2;
    -- Posição do bit que escolhe o dobro do multiplicando.
    constant BOOTH_TWO : natural := 1;
    -- Posição do bit que escolhe o multiplicando.
    constant BOOTH_ONE : natural := 0;

    -- '1' quando a multiplicação de funct3 lê rs1 com sinal (MUL, MULH e MULHSU).

    function mul_a_signed (funct3 : funct3_st) return std_logic;

    -- '1' quando a multiplicação de funct3 lê rs2 com sinal (MUL e MULH).

    function mul_b_signed (funct3 : funct3_st) return std_logic;

    -- Recodifica o grupo (q(i+1), q(i), q(i-1)) num dígito Booth radix 4. O radix 2 é o mesmo recodificador com o
    -- grupo (q(i), q(i), q(i-1)).

    function booth_recode (group_bits : std_logic_vector(2 downto 0)) return booth_sel_st;

    -- Parcela do dígito sel, com um bit a mais que o multiplicando. Com BOOTH_NEG ela sai invertida, e quem soma
    -- acrescenta 1 para completar o complemento de dois.

    function booth_addend (multiplicand : std_logic_vector; sel : booth_sel_st) return std_logic_vector;

end package muldiv_consts;

package body muldiv_consts is

    function mul_a_signed (funct3 : funct3_st) return std_logic is
    begin

        if funct3 = FUNCT3_MULHU then
            return '0';
        end if;

        return '1';

    end function mul_a_signed;

    function mul_b_signed (funct3 : funct3_st) return std_logic is
    begin

        if funct3 = FUNCT3_MULHU or funct3 = FUNCT3_MULHSU then
            return '0';
        end if;

        return '1';

    end function mul_b_signed;

    function booth_recode (group_bits : std_logic_vector(2 downto 0)) return booth_sel_st is

        -- Os três bits do grupo, do mais significativo ao menos significativo.
        alias bits : std_logic_vector(2 downto 0) is group_bits;
        -- Seleção calculada.
        variable sel : booth_sel_st;

    begin

        sel(BOOTH_ONE) := bits(1) xor bits(0);
        sel(BOOTH_TWO) := (bits(2) and (not bits(1)) and (not bits(0))) or ((not bits(2)) and bits(1) and bits(0));
        sel(BOOTH_NEG) := bits(2) and (not (bits(1) and bits(0)));
        return sel;

    end function booth_recode;

    function booth_addend (multiplicand : std_logic_vector; sel : booth_sel_st) return std_logic_vector is

        -- Multiplicando com o índice começando em zero.
        alias m : std_logic_vector(multiplicand'length - 1 downto 0) is multiplicand;
        -- Parcela calculada.
        variable addend : std_logic_vector(multiplicand'length downto 0);

    begin

        for i in addend'range loop
            if i = m'length then
                addend(i) := (sel(BOOTH_ONE) or sel(BOOTH_TWO)) and m(m'length - 1);
            elsif i = 0 then
                addend(i) := sel(BOOTH_ONE) and m(0);
            else
                addend(i) := (sel(BOOTH_ONE) and m(i)) or (sel(BOOTH_TWO) and m(i - 1));
            end if;
            addend(i) := addend(i) xor sel(BOOTH_NEG);
        end loop;

        return addend;

    end function booth_addend;

end package body muldiv_consts;
