-- =============================================================================
-- Pacotes do trace de dados da E-Trace (etrace_data)
--
-- Monta o te_data de cada acesso que a RHTI informa, nos formatos revisados da extensão de acessos múltiplos: load e
-- store (format 00, ou 01 num acesso do Zcmp) e CSR (format 10). O valor vai inteiro. O endereço vai inteiro ou, com
-- a compressão ligada, como diferença para o do último acesso do mesmo tamanho, que o decodificador guarda. Um novo
-- começo (i_restart) volta a mandar o primeiro endereço de cada tamanho inteiro. A carga leva o campo type em '1'.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.utils_pkg.all;
use work.pipeline_types.all;
use work.rhti_pkg.all;
use work.etrace_pkg.all;

entity etrace_data is
    port (
        -- Sinal de clock.
        i_clk        : in    std_logic;
        -- Esquece os endereços anteriores.
        i_restart    : in    std_logic;
        -- Interface de dados da RHTI.
        i_data       : in    rhti_data_t;
        -- O pacote montado neste ciclo será enviado.
        i_sent       : in    std_logic;
        -- Omitir os valores.
        i_no_value   : in    std_logic;
        -- Omitir os endereços.
        i_no_address : in    std_logic;
        -- Endereço como diferença.
        i_difference : in    std_logic;
        -- Carga do pacote, com o sinal estendido.
        o_payload    : out   te_payload_st
    );
end entity etrace_data;

architecture rtl of etrace_data is

    -- Endereços anteriores, um por tamanho de acesso.
    type addresses_t is array (0 to 2) of word_st;

    -- Endereço do último acesso de cada tamanho.
    signal last_q : addresses_t := (others => (others => '0'));
    -- Há um endereço anterior desse tamanho.
    signal known_q : std_logic_vector(2 downto 0) := "000";
    -- Índice do tamanho do acesso atual.
    signal size : natural range 0 to 2;
    -- O acesso é a um CSR.
    signal is_csr : boolean;

    -- Estende o bit mais alto do pacote até o fim da carga, depois do campo type.
    function extend (
        packet : std_logic_vector
    ) return te_payload_st is
    begin

        return std_logic_vector(resize(signed(packet & '1'), TE_PAYLOAD_BITS));

    end function extend;

begin

    size   <= 2 when i_data.dsize(1) = '1' else to_integer(unsigned'(0 => i_data.dsize(0)));
    is_csr <= i_data.dtype = RHTI_DTYPE_CSR_READWRITE or i_data.dtype = RHTI_DTYPE_CSR_READSET or
              i_data.dtype = RHTI_DTYPE_CSR_READCLEAR;

    proc_payload : process (all) is

        -- Os dois bits de format.
        variable group_bits : std_logic_vector(1 downto 0);
        -- Subformato de um load ou store: store no bit 1 e desalinhado no bit 0.
        variable subformat : std_logic_vector(1 downto 0);
        -- Campo diff: endereço em diferença com o valor inteiro, ou os dois inteiros.
        variable diff : std_logic_vector(1 downto 0);
        -- Diferença para o endereço anterior.
        variable relative : std_logic;
        -- Endereço enviado.
        variable address : word_st;
        -- O acesso e o endereço anterior estão alinhados ao tamanho.
        variable aligned : boolean;
        -- Valor acessado, ou o lido do CSR.
        variable value : word_st;
        -- Operando de um acesso a CSR.
        variable operand : word_st;
        -- Número do CSR.
        variable number : std_logic_vector(11 downto 0);

    begin

        relative := i_difference and known_q(size);
        address  := i_data.daddr;
        if relative = '1' then
            address := std_logic_vector(unsigned(i_data.daddr) - unsigned(last_q(size)));
        end if;

        aligned := (size = 0) or
                   (size = 1 and i_data.daddr(0) = '0' and (relative = '0' or last_q(size)(0) = '0')) or
                   (size = 2 and i_data.daddr(1 downto 0) = "00" and
                    (relative = '0' or last_q(size)(1 downto 0) = "00"));
        if aligned then
            address := std_logic_vector(shift_right(signed(address), size));
        end if;

        group_bits := "00";
        if i_data.dtype = RHTI_DTYPE_MULTI_LOAD or i_data.dtype = RHTI_DTYPE_MULTI_STORE then
            group_bits := "01";
        end if;
        subformat := i_data.dtype(0) & to_sl(not aligned);
        diff      := relative & '0';
        value     := i_data.data(XLEN - 1 downto 0);
        operand   := i_data.data(XLEN - 1 downto 0);
        number    := i_data.daddr(11 downto 0);

        if is_csr then
            value := i_data.data(RHTI_DATA_WIDTH - 1 downto XLEN);
            -- Um CSR só de leitura não leva o operando.
            if i_no_value = '1' then
                o_payload <= extend(number(5 downto 0) & number(11 downto 6) & "0" & i_data.dtype & "10");
            elsif number(11 downto 10) = "11" then
                o_payload <= extend(number(5 downto 0) & number(11 downto 6) & value & "11" & "00" & i_data.dtype &
                                        "10");
            else
                o_payload <= extend(number(5 downto 0) & operand & "11" & number(11 downto 6) & value & "11" & "00" &
                                        i_data.dtype & "10");
            end if;
        elsif i_no_address = '1' then
            o_payload <= extend(value & "00" & i_data.dsize & subformat & group_bits);
        elsif i_no_value = '1' then
            o_payload <= extend(address & relative & i_data.dsize & subformat & group_bits);
        else

            case size is

                when 0 =>
                    o_payload <= extend(address & value(7 downto 0) & diff & i_data.dsize & subformat & group_bits);

                when 1 =>
                    o_payload <= extend(address & value(15 downto 0) & "1" & diff & i_data.dsize & subformat &
                                            group_bits);

                when 2 =>
                    o_payload <= extend(address & value & "11" & diff & i_data.dsize & subformat & group_bits);

            end case;

        end if;

    end process proc_payload;

    proc_last : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_restart = '1' then
                known_q <= "000";
            elsif i_sent = '1' and not is_csr then
                known_q(size) <= not i_no_address;
                last_q(size)  <= i_data.daddr;
            end if;
        end if;

    end process proc_last;

end architecture rtl;
