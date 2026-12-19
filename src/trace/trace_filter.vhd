-- =============================================================================
-- Filtro do codificador de trace (trace_filter)
--
-- O filtro 0 da Trace Control Interface com dois comparadores, combinacional: decide se o evento entra no trace de
-- instruções, se o acesso entra no trace de dados e se o comparador pede um pacote com o endereço. Sem filtro
-- escolhido para um fluxo, tudo entra nele. Os critérios ligados têm de casar juntos.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.rhti_pkg.all;
use work.trace_encoder_pkg.all;

entity trace_filter is
    port (
        -- O filtro 0.
        i_filter : in    te_filter_t;
        -- O comparador 0.
        i_first  : in    te_comparator_t;
        -- O comparador 1.
        i_second : in    te_comparator_t;
        -- O filtro 0 qualifica o trace de instruções.
        i_filter_instr : in    std_logic;
        -- O filtro 0 qualifica o trace de dados.
        i_filter_data  : in    std_logic;
        -- Evento de instrução.
        i_rhti   : in    rhti_instr_t;
        -- Endereço do acesso a dados.
        i_daddr  : in    word_st;
        -- O evento entra no trace de instruções.
        o_instr  : out   std_logic;
        -- O acesso entra no trace de dados.
        o_data   : out   std_logic;
        -- Um comparador pede o endereço desta instrução.
        o_notify : out   std_logic
    );
end entity trace_filter;

architecture rtl of trace_filter is

    -- Os dois comparadores, para o generate.
    signal comparators : te_comparators_t;

    -- Resultado primário de cada comparador.
    signal primary : std_logic_vector(0 to 1);
    -- Resultado de cada comparador.
    signal matched : std_logic_vector(0 to 1);
    -- O evento de instrução satisfaz o filtro.
    signal pass : std_logic;

    -- Compara a entrada com o valor pela função escolhida.
    function compare (
        fn    : std_logic_vector(2 downto 0);
        value : word_st;
        match : word_st
    ) return std_logic is

        -- Resultado da comparação.
        variable result : boolean;

    begin

        case fn is

            when "000" =>
                result := value = match;

            when "001" =>
                result := value /= match;

            when "010" =>
                result := unsigned(value) < unsigned(match);

            when "011" =>
                result := unsigned(value) <= unsigned(match);

            when "100" =>
                result := unsigned(value) > unsigned(match);

            when "101" =>
                result := unsigned(value) >= unsigned(match);

            when "110" =>
                result := false;

            when others =>
                result := true;

        end case;

        if result then
            return '1';
        end if;

        return '0';

    end function compare;

begin

    comparators <= (0 => i_first, 1 => i_second);

    gen_comparators : for i in 0 to 1 generate
        -- Entradas escolhidas.
        signal first : word_st;
        -- Entrada do comparador secundário.
        signal second : word_st;
        -- Resultado secundário.
        signal secondary : std_logic;
    begin

        with comparators(i).primary_input select first <=
            i_rhti.iaddr when "00",
            i_rhti.ctx when "01",
            i_rhti.tval when "10",
            i_daddr when others;

        with comparators(i).secondary_input select second <=
            i_rhti.iaddr when "00",
            i_rhti.ctx when "01",
            i_rhti.tval when "10",
            i_daddr when others;

        primary(i) <= compare(comparators(i).primary_function, first,
                              comparators(i).primary_match);
        secondary  <= compare(comparators(i).secondary_function, second,
                              comparators(i).secondary_match);

        with comparators(i).match_mode select matched(i) <=
            primary(i) and secondary when "01",
            not (primary(i) and secondary) when "10",
            primary(i) when others;

    end generate gen_comparators;

    proc_filter : process (all) is

        -- Filtro em avaliação.
        variable filter : te_filter_t;
        -- Resultado em montagem.
        variable result : std_logic;

    begin

        filter := i_filter;
        result := filter.enable;

        if filter.match_privilege = '1' then
            result := result and filter.privileges(to_integer(unsigned(i_rhti.priv)));
        end if;

        if filter.match_cause = '1' then
            result := result and not i_rhti.iretire and filter.causes(to_integer(unsigned(i_rhti.cause)));
        end if;

        if filter.match_interrupt = '1' then
            if filter.interrupt = '1' then
                result := result and not i_rhti.iretire and i_rhti.itype(1);
            else
                result := result and not i_rhti.iretire and i_rhti.itype(0);
            end if;
        end if;

        if filter.match_first = '1' then
            result := result and matched(to_integer(unsigned'(0 => filter.first_select)));
        end if;

        if filter.match_second = '1' then
            result := result and matched(to_integer(unsigned'(0 => filter.second_select)));
        end if;

        pass <= result;

    end process proc_filter;

    o_instr <= pass or not i_filter_instr;
    o_data  <= pass or not i_filter_data;

    o_notify <= (primary(0) and comparators(0).primary_notify) or
                (primary(1) and comparators(1).primary_notify);

end architecture rtl;
