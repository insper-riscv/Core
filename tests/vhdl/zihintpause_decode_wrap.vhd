-- ============================================================================
-- Envoltório de prova do zihintpause_decode
-- ============================================================================
-- Expõe a dica e o claim, que uma dica nunca levanta.
-- A netlist Verilog do GHDL não nomeia os campos de um record de porta, então
-- as propriedades formais olham estas portas simples.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.decode_pkg.all;

entity zihintpause_decode_wrap is
    port (
        -- Instrução de 32 bits aplicada ao decodificador.
        i_instr : in    word_st;
        -- A instrução é uma dica.
        o_is_hint    : out   std_logic;
        -- Claim do decodificador.
        o_claim      : out   std_logic
    );
end entity zihintpause_decode_wrap;

architecture rtl of zihintpause_decode_wrap is

    -- Record devolvido pelo decodificador.
    signal dec : decode_t;

begin

    inst_decode : entity work.zihintpause_decode
        port map (
            i_instr => i_instr,
            o_dec   => dec
        );

    o_is_hint <= dec.hint;
    o_claim <= dec.claim;

end architecture rtl;
