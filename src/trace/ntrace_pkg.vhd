-- =============================================================================
-- Tipos internos do codificador N-Trace (ntrace_pkg)
--
-- A descrição de uma mensagem antes do empacotamento: o TCODE, os campos fixos que vêm depois do SRC e os campos de
-- tamanho variável, na ordem em que saem.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;

package ntrace_pkg is

    -- Bits do maior campo de tamanho variável: o carimbo de tempo.
    constant NT_FIELD_BITS : natural := 48;
    -- Campos de tamanho variável de uma mensagem, o último reservado ao carimbo de tempo.
    constant NT_FIELDS : natural := 4;
    -- Bytes da maior mensagem.
    constant NT_MESSAGE_BYTES : natural := 32;

    -- TCODE de cada mensagem.
    constant NT_OWNERSHIP            : natural := 2;
    -- NT_DIRECT_BRANCH do grupo acima.
    constant NT_DIRECT_BRANCH        : natural := 3;
    -- NT_INDIRECT_BRANCH do grupo acima.
    constant NT_INDIRECT_BRANCH      : natural := 4;
    -- NT_ERROR do grupo acima.
    constant NT_ERROR                : natural := 8;
    -- NT_SYNC do grupo acima.
    constant NT_SYNC                 : natural := 9;
    -- NT_DIRECT_BRANCH_SYNC do grupo acima.
    constant NT_DIRECT_BRANCH_SYNC   : natural := 11;
    -- NT_INDIRECT_BRANCH_SYNC do grupo acima.
    constant NT_INDIRECT_BRANCH_SYNC : natural := 12;
    -- NT_RESOURCE_FULL do grupo acima.
    constant NT_RESOURCE_FULL        : natural := 27;
    -- NT_HISTORY_BRANCH do grupo acima.
    constant NT_HISTORY_BRANCH       : natural := 28;
    -- NT_HISTORY_BRANCH_SYNC do grupo acima.
    constant NT_HISTORY_BRANCH_SYNC  : natural := 29;
    -- NT_REPEAT_BRANCH do grupo acima.
    constant NT_REPEAT_BRANCH        : natural := 30;
    -- NT_CORRELATION do grupo acima.
    constant NT_CORRELATION          : natural := 33;

    -- Valores de um campo de tamanho variável.
    subtype nt_value_st is std_logic_vector(NT_FIELD_BITS - 1 downto 0);

    -- Os campos de tamanho variável.
    type nt_values_t is array (0 to NT_FIELDS - 1) of nt_value_st;

    -- Uma mensagem por empacotar.
    type nt_message_t is record
        -- Há uma mensagem.
        valid : std_logic;
        -- TCODE; 0 nenhum.
        tcode : natural range 0 to 63;
        -- Campos fixos depois do SRC, o primeiro nos bits baixos, e a largura deles.
        fixed : std_logic_vector(7 downto 0);
        width : natural range 0 to 8;
        -- Campos variáveis presentes, um bit por campo.
        present : std_logic_vector(0 to NT_FIELDS - 1);
        -- Valores dos campos variáveis.
        values : nt_values_t;
    end record nt_message_t;

    -- Nenhuma mensagem.
    constant NT_NONE : nt_message_t := (
        valid   => '0',
        tcode   => 0,
        fixed   => (others => '0'),
        width   => 0,
        present => (others => '0'),
        values  => (others => (others => '0'))
    );

end package ntrace_pkg;
