-- =============================================================================
-- Envelope dos pacotes da E-Trace (etrace_packer)
--
-- Combinacional: corta os bytes altos que só repetem o sinal (compressão por sinal) e põe o cabeçalho do
-- Unformatted Trace & Diagnostic Data Packet Encapsulation 1.0 (length, flow em zero e extend em zero) e o srcID de
-- um byte, quando há, antes da carga.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.etrace_pkg.all;

entity etrace_packer is
    port (
        -- Carga com o sinal estendido até o fim.
        i_payload   : in    te_payload_st;
        -- O pacote leva o srcID.
        i_source_on : in    std_logic;
        -- Identificador da fonte.
        i_source    : in    std_logic_vector(7 downto 0);
        -- Bytes do pacote, o primeiro nos bits 7 a 0.
        o_bytes     : out   std_logic_vector(8 * TE_PACKET_BYTES - 1 downto 0);
        -- Número de bytes do pacote.
        o_length    : out   natural range 1 to TE_PACKET_BYTES
    );
end entity etrace_packer;

architecture rtl of etrace_packer is

    -- O byte só repete o bit de sinal do anterior.
    signal redundant : std_logic_vector(TE_PAYLOAD_BYTES - 1 downto 1);
    -- Bytes da carga depois da compressão.
    signal payload_bytes : natural range 1 to TE_PAYLOAD_BYTES;

begin

    gen_redundant : for k in 1 to TE_PAYLOAD_BYTES - 1 generate
        redundant(k) <= '1' when i_payload(8 * k + 7 downto 8 * k) = (7 downto 0 => i_payload(8 * k - 1)) else '0';
    end generate gen_redundant;

    proc_length : process (all) is

        -- Maior byte que não pode sair, mais um.
        variable count : natural range 1 to TE_PAYLOAD_BYTES;

    begin

        count := 1;

        for k in 1 to TE_PAYLOAD_BYTES - 1 loop
            if redundant(k) = '0' then
                count := k + 1;
            end if;
        end loop;

        payload_bytes <= count;

    end process proc_length;

    o_bytes  <= i_payload & i_source & std_logic_vector(to_unsigned(payload_bytes, 8)) when i_source_on = '1' else
                x"00" & i_payload & std_logic_vector(to_unsigned(payload_bytes, 8));
    o_length <= payload_bytes + 2 when i_source_on = '1' else payload_bytes + 1;

end architecture rtl;
