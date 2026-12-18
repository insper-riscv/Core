-- =============================================================================
-- Constantes da extensão Zcmt (salto por tabela)
--
-- Codificação de cm.jt e cm.jalt no quadrante 2 (os bits [15:10] valem 101000 e
-- os bits [9:2] são o índice), o CSR jvt e o formato da tabela: uma palavra por
-- entrada, com a base alinhada a 64 bytes.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;

package zcmt_consts is

    -- Bits [15:10] de cm.jt e cm.jalt.
    constant C_FUNCT6_TABLE_JUMP : std_logic_vector(5 downto 0) := "101000";

    -- Índice a partir do qual a instrução é cm.jalt (liga em ra); abaixo dele é cm.jt.
    constant C_JALT_FIRST_INDEX : natural := 32;

    -- Endereço do CSR jvt (base da tabela e modo), acessível no modo U.
    constant ADDR_JVT : std_logic_vector(11 downto 0) := x"017";

    -- Bits baixos de jvt que são o campo mode: só o modo 0 existe, e a base é alinhada a 64 bytes.
    constant C_JVT_MODE_BITS : natural := 6;

end package zcmt_consts;
