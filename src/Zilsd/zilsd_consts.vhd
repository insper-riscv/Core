-- =============================================================================
-- Constantes das instruções de par de registradores (Zilsd)
--
-- ld e sd em RV32 reusam o funct3 de doubleword dos opcodes LOAD e STORE, e a
-- segunda palavra do par fica quatro bytes depois da primeira.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;

package zilsd_consts is

    -- funct3 de ld e de sd.
    constant FUNCT3_DOUBLE : funct3_st := "011";

    -- Distância em bytes da segunda palavra do par.
    constant PAIR_STEP : word_st := std_logic_vector'(x"00000004");

end package zilsd_consts;
