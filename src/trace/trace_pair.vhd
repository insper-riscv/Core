-- =============================================================================
-- Junção do par da Zilsd e da Zclsd no registro de retirada (trace_pair)
--
-- ld e sd (e as formas comprimidas) rodam como duas micro-operações de palavra, e
-- só a segunda retira. Esta entidade guarda o acesso da primeira e, na retirada,
-- reescreve o registro do trace_retire como um acesso de 8 bytes:
--   - mem_addr é o menor dos dois endereços, com os 8 bits da máscara em '1' e o
--     valor do registrador ímpar na metade alta do dado;
--   - num ld, rd_addr é o registrador par e rd_wdata traz os dois valores (rd x0
--     continua sem escrita);
--   - num sd, rs2_addr é o registrador par e rs2_rdata traz os dois valores.
-- Uma exceção ou uma interrupção descarta o que foi guardado. Só existe com
-- rvfi_trace e ISA_ZILSD.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.trace_pkg.all;

entity trace_pair is
    port (
        -- Sinal de clock principal do processador.
        i_clk     : in    std_logic;
        -- Sinal de reset ativo em '1', síncrono.
        i_rst     : in    std_logic;
        -- Dados da instrução ou micro-operação em WB.
        i_wb      : in    trace_wb_t;
        -- '1' no primeiro ciclo de uma instrução ou micro-operação válida em WB.
        i_retired : in    std_logic;
        -- '1' no ciclo em que os dados em i_wb são de uma instrução que gerou uma exceção.
        i_trap    : in    std_logic;
        -- '1' no ciclo em que os dados em i_wb são de uma interrupção.
        i_irq     : in    std_logic;
        -- Dado que o estágio WB escreve, já estendido no caso de um load.
        i_rd_data : in    word_st;
        -- Registro que o trace_retire monta.
        i_trace   : in    trace_t;
        -- Registro com o par junto.
        o_trace   : out   trace_t
    );
end entity trace_pair;

architecture rtl of trace_pair is

    -- A micro-operação em WB é a primeira de um par: não retira e não é do Zcmp.
    signal first_half : std_logic;
    -- A primeira micro-operação do par em andamento já passou.
    signal held_q : std_logic := '0';
    -- Endereço do acesso dela.
    signal addr_q : word_st := (others => '0');
    -- Valor que ela carregou.
    signal load_q : word_st := (others => '0');
    -- Valor do registrador fonte de um store dela.
    signal store_q : word_st := (others => '0');

begin

    -- O Zcmp (quadrante 2, funct3 101) é a outra sequência com micro-operações que não retiram.
    first_half <= '1' when i_wb.skip = '1' and
                           (i_wb.insn(1 downto 0) /= "10" or i_wb.insn(15 downto 13) /= "101") else
                  '0';

    proc_first : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_trap = '1' or i_irq = '1' then
                held_q <= '0';
            elsif i_retired = '1' then
                held_q <= first_half;
                if first_half = '1' then
                    addr_q  <= i_wb.mem_addr;
                    load_q  <= i_rd_data;
                    store_q <= i_wb.rs2_rdata;
                end if;
            end if;
        end if;

    end process proc_first;

    proc_merge : process (all) is

        -- Registro em montagem.
        variable rec : trace_t;
        -- A micro-operação guardada acessou a palavra alta.
        variable held_high : boolean;
        -- Valores das duas micro-operações, o da baixa primeiro.
        variable load_low, load_high, store_low, store_high : word_st;

    begin

        rec        := i_trace;
        held_high  := unsigned(addr_q) = unsigned(i_wb.mem_addr) + 4;
        load_low   := i_rd_data when held_high else load_q;
        load_high  := load_q when held_high else i_rd_data;
        store_low  := i_wb.rs2_rdata when held_high else store_q;
        store_high := store_q when held_high else i_wb.rs2_rdata;

        if held_q = '1' and i_trace.valid = '1' then
            if not held_high then
                rec.mem_addr := addr_q;
            end if;

            if i_wb.is_load = '1' then
                rec.mem_rmask                                                          := (others => '1');
                rec.mem_rdata(XLEN - 1 downto 0)                                       := load_low;
                rec.mem_rdata(trace_data_st'high downto trace_data_st'length - XLEN) := load_high;
                if i_trace.rd_addr /= (i_trace.rd_addr'range => '0') then
                    rec.rd_addr(0)                                                        := '0';
                    rec.rd_wdata(XLEN - 1 downto 0)                                       := load_low;
                    rec.rd_wdata(trace_data_st'high downto trace_data_st'length - XLEN) := load_high;
                end if;
            elsif i_wb.is_store = '1' then
                rec.rs2_addr(0)                                                         := '0';
                rec.mem_wmask                                                           := (others => '1');
                rec.rs2_rdata(XLEN - 1 downto 0)                                        := store_low;
                rec.rs2_rdata(trace_data_st'high downto trace_data_st'length - XLEN) := store_high;
                rec.mem_wdata(XLEN - 1 downto 0)                                        := store_low;
                rec.mem_wdata(trace_data_st'high downto trace_data_st'length - XLEN) := store_high;
            end if;
        end if;

        o_trace <= rec;

    end process proc_merge;

end architecture rtl;
