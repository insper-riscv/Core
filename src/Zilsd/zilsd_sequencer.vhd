-- =============================================================================
-- Sequenciador das instruções de par de registradores (Zilsd e Zclsd)
--
-- ld rd, imm(rs1) e sd rs2, imm(rs1) viram dois acessos de palavra, um por ciclo
-- em que o estágio ID entrega uma instrução ao ID/EX (i_accept): lw ou sw do
-- registrador par em imm e do ímpar em imm + 4. A instrução de 32 bits chega já
-- expandida pelo descompressor, então c.ld, c.sd, c.ldsp e c.sdsp (Zclsd) passam
-- pelo mesmo caminho.
--
-- A micro-operação mantém o imediato da instrução e o_hi pede ao estágio ID que
-- some quatro a ele, porque imm + 4 pode não caber nos 12 bits do campo.
--
--   - O registrador base só é escrito pela última micro-operação: se rs1 é o
--     registrador par de um ld, a palavra alta vem primeiro. Assim uma exceção no
--     meio deixa o estado que permite repetir a instrução inteira (mepc é o
--     endereço dela).
--   - Uma interrupção não é tomada entre as duas micro-operações.
--   - ld com rd x0 descarta as duas palavras sem escrever x1, e sd com rs2 x0
--     grava duas palavras zero sem ler x1.
--   - Registrador par ímpar é reservado: a instrução passa sem mudança e o
--     decodificador a trata como ilegal.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.zilsd_consts.all;

entity zilsd_sequencer is
    port (
        -- Sinal de clock.
        i_clk    : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst    : in    std_logic;
        -- Instrução de 32 bits do ciclo, já expandida.
        i_instr  : in    word_st;
        -- A instrução em IF/ID é válida.
        i_valid  : in    std_logic;
        -- O estágio ID entrega a micro-operação ao ID/EX neste ciclo.
        i_accept : in    std_logic;
        -- O IF/ID é descartado neste ciclo: a sequência recomeça do início.
        i_flush  : in    std_logic;
        -- A instrução é ld ou sd e o sequenciador produz a instrução de ID.
        o_active : out   std_logic;
        -- Micro-operação de 32 bits deste ciclo.
        o_instr  : out   word_st;
        -- Há mais uma micro-operação depois desta: IF/ID e PC ficam parados.
        o_more   : out   std_logic;
        -- Esta micro-operação acessa a palavra alta, em imm + 4.
        o_hi     : out   std_logic
    );
end entity zilsd_sequencer;

architecture rtl of zilsd_sequencer is

    -- A primeira micro-operação já foi entregue.
    signal second_q : std_logic := '0';
    -- A instrução é ld com rd par.
    signal is_ld : std_logic;
    -- A instrução é sd com rs2 par.
    signal is_sd : std_logic;
    -- A instrução é ld ou sd.
    signal active : std_logic;
    -- O registrador base é o par de um ld: a palavra alta vem primeiro.
    signal hi_first : std_logic;
    -- Palavra acessada neste ciclo ('1' é a alta).
    signal hi : std_logic;

begin

    is_ld  <= to_sl(i_instr(6 downto 0) = OPCODE_LOAD and i_instr(14 downto 12) = FUNCT3_DOUBLE and
                        i_instr(7) = '0');
    is_sd  <= to_sl(i_instr(6 downto 0) = OPCODE_STORE and i_instr(14 downto 12) = FUNCT3_DOUBLE and
                        i_instr(20) = '0');
    active <= (is_ld or is_sd) and i_valid;

    hi_first <= is_ld and to_sl(i_instr(19 downto 15) = i_instr(11 downto 7));
    hi       <= hi_first xor second_q;

    o_active <= active;
    o_more   <= active and (not second_q);
    o_hi     <= active and hi;

    proc_micro : process (i_instr, is_ld, hi) is

        -- Micro-operação em montagem.
        variable micro : word_st;

    begin

        micro               := i_instr;
        micro(14 downto 12) := FUNCT3_LW;

        -- O registrador x0 não forma par: a palavra alta também é x0.
        if is_ld = '1' then
            if i_instr(11 downto 7) /= REG_ZERO then
                micro(7) := hi;
            end if;
        elsif i_instr(24 downto 20) /= REG_ZERO then
            micro(20) := hi;
        end if;

        o_instr <= micro;

    end process proc_micro;

    proc_second : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_flush = '1' then
                second_q <= '0';
            elsif i_accept = '1' and active = '1' then
                second_q <= not second_q;
            end if;
        end if;

    end process proc_second;

end architecture rtl;
