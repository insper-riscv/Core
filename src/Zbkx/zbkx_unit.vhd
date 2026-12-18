-- =============================================================================
-- Unidade de execução da extensão Zbkx (permutação por tabela)
--
-- rs1 é a tabela e rs2 traz os índices. Em xperm4 cada nibble do resultado é o
-- nibble de rs1 apontado pelo nibble de mesma posição de rs2, e em xperm8 o
-- mesmo vale para bytes; um índice fora da tabela dá zero. A tabela é lida por
-- multiplexadores completos, então a latência não depende do dado.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.zbkx_consts.all;

entity zbkx_unit is
    port (
        -- Código de operação da instrução em EX (alu_op_st).
        i_op     : in    alu_op_st;
        -- Valor de rs1 (a tabela), com o adiantamento já aplicado.
        i_a      : in    word_st;
        -- Valor de rs2 (os índices), com o adiantamento já aplicado.
        i_b      : in    word_st;
        -- Resultado da instrução.
        o_result : out   word_st
    );
end entity zbkx_unit;

architecture rtl of zbkx_unit is

    -- Resultado de xperm4.
    signal perm4 : word_st;
    -- Resultado de xperm8.
    signal perm8 : word_st;

begin

    proc_perm4 : process (i_a, i_b) is

        -- Nibble escolhido até agora.
        variable picked : std_logic_vector(3 downto 0);

    begin

        for lane in 0 to (XLEN / 4) - 1 loop

            picked := (others => '0');

            for entry in 0 to (XLEN / 4) - 1 loop
                if unsigned(i_b((4 * lane) + 3 downto 4 * lane)) = entry then
                    picked := i_a((4 * entry) + 3 downto 4 * entry);
                end if;
            end loop;

            perm4((4 * lane) + 3 downto 4 * lane) <= picked;

        end loop;

    end process proc_perm4;

    proc_perm8 : process (i_a, i_b) is

        -- Byte escolhido até agora.
        variable picked : std_logic_vector(7 downto 0);

    begin

        for lane in 0 to (XLEN / 8) - 1 loop

            picked := (others => '0');

            for entry in 0 to (XLEN / 8) - 1 loop
                if unsigned(i_b((8 * lane) + 7 downto 8 * lane)) = entry then
                    picked := i_a((8 * entry) + 7 downto 8 * entry);
                end if;
            end loop;

            perm8((8 * lane) + 7 downto 8 * lane) <= picked;

        end loop;

    end process proc_perm8;

    o_result <= perm4 when i_op = ZBKX_XPERM4 else perm8;

end architecture rtl;
