-- =============================================================================
-- Empacotamento das mensagens da N-Trace (ntrace_packer)
--
-- Combinacional. Cada byte leva 6 bits de mensagem (MDO, bits 7 a 2) e o MSEO (bits 1 e 0). O TCODE, o SRC e os campos
-- fixos vêm juntos com o primeiro campo variável; cada campo variável termina num limite de byte, com MSEO 01, e o
-- último byte da mensagem leva 11. Um campo variável usa o menor número de bytes que o representa; com i_extend, o
-- endereço (campo 1) usa o menor que o sinal estendido reproduz.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.ntrace_pkg.all;

entity ntrace_packer is
    port (
        -- Mensagem a empacotar.
        i_message   : in    nt_message_t;
        -- A mensagem leva o SRC de 8 bits.
        i_source_on : in    std_logic;
        -- Identificador da fonte.
        i_source    : in    std_logic_vector(7 downto 0);
        -- O endereço é cortado pelo sinal.
        i_extend    : in    std_logic;
        -- Bits do endereço com o sinal estendido até o fim do campo.
        i_sign      : in    std_logic;
        -- Bytes da mensagem, o primeiro nos bits 7 a 0.
        o_bytes     : out   std_logic_vector(8 * NT_MESSAGE_BYTES - 1 downto 0);
        -- Número de bytes.
        o_length    : out   natural range 1 to NT_MESSAGE_BYTES
    );
end entity ntrace_packer;

architecture rtl of ntrace_packer is

    -- Bits de mensagem por byte.
    constant MDO : natural := 6;
    -- Bytes do maior campo, com o cabeçalho na frente do primeiro.
    constant SEGMENT_BYTES : natural := 11;
    -- Bits de um segmento.
    constant SEGMENT_BITS : natural := SEGMENT_BYTES * MDO;

    -- Bits de um segmento e o número de bytes dele.
    type segments_t is array (0 to NT_FIELDS - 1) of std_logic_vector(SEGMENT_BITS - 1 downto 0);
    -- counts_t do grupo acima.
    type counts_t is array (0 to NT_FIELDS - 1) of natural range 0 to SEGMENT_BYTES;

    -- segments do grupo acima.
    signal segments : segments_t;
    -- counts do grupo acima.
    signal counts : counts_t;

    -- Bits significativos de um valor, no mínimo um.
    function length_of (
        value : std_logic_vector
    ) return natural is

        -- Comprimento em montagem.
        variable result : natural range 1 to NT_FIELD_BITS := 1;

    begin

        for i in 1 to value'length - 1 loop
            if value(i) = '1' then
                result := i + 1;
            end if;
        end loop;

        return result;

    end function length_of;

begin

    proc_segments : process (all) is

        -- Cabeçalho: TCODE, SRC e campos fixos.
        variable header : unsigned(SEGMENT_BITS - 1 downto 0);
        -- Bits do cabeçalho.
        variable head_bits : natural range 0 to 22;
        -- Bits do campo, pelo tamanho.
        variable bits : natural range 1 to NT_FIELD_BITS + 1;
        -- Segmento em montagem.
        variable segment : unsigned(SEGMENT_BITS - 1 downto 0);

    begin

        header              := (others => '0');
        header(5 downto 0)  := to_unsigned(i_message.tcode, 6);
        head_bits           := 6;
        if i_source_on = '1' then
            header(13 downto 6) := unsigned(i_source);
            head_bits           := 14;
        end if;
        header := header or shift_left(resize(unsigned(i_message.fixed), SEGMENT_BITS), head_bits);
        head_bits := head_bits + i_message.width;

        for i in 0 to NT_FIELDS - 1 loop
            bits := length_of(i_message.values(i));
            -- Endereço com o sinal: um bit a mais que o último que difere dele.
            if i = 1 and i_extend = '1' then
                if i_sign = '1' then
                    bits := length_of(not i_message.values(i)) + 1;
                else
                    bits := length_of(i_message.values(i)) + 1;
                end if;
            end if;

            segment := resize(unsigned(i_message.values(i)), SEGMENT_BITS);
            if i = 0 then
                segment := shift_left(segment, head_bits) or header;
                bits    := bits + head_bits;
                if i_message.present(0) = '0' then
                    segment := header;
                    bits    := head_bits;
                end if;
            end if;

            segments(i) <= std_logic_vector(segment);
            counts(i)   <= (bits + MDO - 1) / MDO;
            if i /= 0 and i_message.present(i) = '0' then
                counts(i) <= 0;
            end if;
        end loop;

    end process proc_segments;

    proc_bytes : process (all) is

        -- Byte em montagem e o segmento que ele percorre.
        variable position : natural range 0 to NT_MESSAGE_BYTES;
        -- Bytes em montagem.
        variable bytes : std_logic_vector(8 * NT_MESSAGE_BYTES - 1 downto 0);

    begin

        bytes    := (others => '1');
        position := 0;

        for i in 0 to NT_FIELDS - 1 loop

            for k in 0 to SEGMENT_BYTES - 1 loop
                if k < counts(i) and position < NT_MESSAGE_BYTES then
                    bytes(8 * position + 7 downto 8 * position + 2) := segments(i)(MDO * k + MDO - 1 downto MDO * k);
                    bytes(8 * position + 1 downto 8 * position)     := "00";
                    if k = counts(i) - 1 and i_message.present(i) = '1' then
                        bytes(8 * position) := '1';
                    end if;
                    position := position + 1;
                end if;
            end loop;

        end loop;

        -- O último byte termina a mensagem.
        o_length <= 1;
        if position /= 0 then
            bytes(8 * (position - 1) + 1 downto 8 * (position - 1)) := "11";
            o_length <= position;
        end if;

        o_bytes <= bytes;

    end process proc_bytes;

end architecture rtl;
