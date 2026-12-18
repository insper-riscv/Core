-- ============================================================================
-- Banco de CSRs dos contadores de eventos (Zihpm e Sscofpmf)
-- ============================================================================
-- Decodifica os endereços de mhpmeventK, mhpmcounterK, as metades altas, os
-- espelhos somente leitura e, com ISA_SSCOFPMF, mhpmeventKh, e os atende com o
-- hpm_counter_bank. Os 7 bits altos escolhem a faixa e os 5 baixos o índice.
--
-- o_known diz que o endereço é deste banco. mcountinhibit é do banco dele
-- (i_sel_inhibit), e aqui estão só os bits de 3 em diante dele.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.csr_addr_consts.all;
use work.csr_event_consts.all;
use work.csr_value_consts.all;

entity csr_hpm_bank is
    generic (
        -- Quantidade de contadores de eventos reais.
        hpm_counters      : natural range 0 to HPM_MAX_COUNTERS := HPM_MAX_COUNTERS;
        -- Largura em bits de cada contador de eventos real.
        hpm_width         : natural range 0 to 64               := 64;
        -- A leitura do banco sai de um registrador e vale um ciclo depois.
        registered_read   : boolean                             := false;
        -- O vetor de eventos é registrado.
        registered_events : boolean                             := false
    );
    port (
        -- Sinal de clock do sistema.
        i_clk         : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst         : in    std_logic;
        -- Endereço de 12 bits do CSR.
        i_addr        : in    std_logic_vector(11 downto 0);
        -- Código funct3 da operação CSR (RW, RS, RC).
        i_op          : in    funct3_st;
        -- Operando da operação CSR (rs1 ou zimm).
        i_wdata       : in    word_st;
        -- O modo corrente é M (MINH e UINH dos seletores de evento).
        i_priv_m      : in    std_logic := '1';
        -- Efetiva a escrita de uma instrução CSR em endereço de leitura e escrita neste ciclo.
        i_we          : in    std_logic;
        -- O endereço é o de mcountinhibit.
        i_sel_inhibit : in    std_logic;
        -- Vetor de eventos, um bit por código de evento.
        i_events      : in    std_logic_vector(EVENT_VECTOR_WIDTH - 1 downto 0);
        -- O endereço é deste banco.
        o_known       : out   std_logic;
        -- Valor lido, zero fora deste banco e de mcountinhibit.
        o_rdata       : out   word_st;
        -- A leitura registrada do endereço pede um ciclo de espera.
        o_bank_read   : out   std_logic;
        -- Pedido de interrupção de estouro de contador.
        o_ovf_irq     : out   std_logic
    );
end entity csr_hpm_bank;

architecture rtl of csr_hpm_bank is

    -- O endereço é o de mcountinhibit.
    alias is_inhibit_addr : std_logic is i_sel_inhibit;
    -- O endereço é de um CSR deste banco.
    signal own_addr       : std_logic;

    -- Dado de escrita do banco do Zihpm: a modificação sobre a leitura do próprio banco.
    signal hpm_wdata        : word_st;
    -- Faixa do endereço (bits [11:5]).
    signal addr_range      : std_logic_vector(6 downto 0);
    -- Índice do endereço dentro da faixa (bits [4:0]).
    signal addr_idx        : std_logic_vector(4 downto 0);
    -- O índice é de um contador de eventos (3 a 31).
    signal idx_is_hpm      : std_logic;
    -- O endereço está na faixa de mcountinhibit e dos seletores de evento.
    signal in_event_range  : std_logic;
    -- O endereço está na faixa das metades altas dos seletores de evento (mhpmeventNh, Sscofpmf).
    signal in_eventh_range : std_logic;
    -- O endereço está numa faixa de metades baixas (de máquina ou espelho).
    signal in_lo_range     : std_logic;
    -- O endereço está numa faixa de metades altas (de máquina ou espelho).
    signal in_hi_range     : std_logic;
    -- Indica que i_addr é um endereço da extensão Zihpm ou de mcountinhibit e o perfil o inclui.
    signal is_ext_addr     : std_logic;
    -- Valor lido pelo banco de contadores de eventos (zero fora dele).
    signal bank_rdata      : word_st;

begin

    addr_range      <= i_addr(11 downto 5);
    addr_idx        <= i_addr(4 downto 0);
    idx_is_hpm      <= '1' when unsigned(addr_idx) >= HPM_FIRST_INDEX else '0';
    in_event_range  <= '1' when addr_range = RANGE_MHPMEVENT else '0';
    in_eventh_range <= '1' when addr_range = RANGE_MHPMEVENTH else '0';
    in_lo_range     <= '1' when (addr_range = RANGE_MHPMCOUNTER or addr_range = RANGE_HPMCOUNTER) else '0';
    in_hi_range     <= '1' when (addr_range = RANGE_MHPMCOUNTERH or addr_range = RANGE_HPMCOUNTERH) else '0';

    -- Uma escrita no banco do Zihpm só pode ler o próprio banco, então o valor antigo dela sai de bank_rdata: o
    -- caminho do minstret (vai-um, retirada pendente e seleção de leitura) não chega aos contadores de eventos.
    with i_op(1 downto 0) select hpm_wdata <=
        i_wdata when CSR_OP_WRITE,
        bank_rdata or i_wdata when CSR_OP_SET,
        bank_rdata and (not i_wdata) when others;

    inst_hpm_bank : entity work.hpm_counter_bank
        generic map (
            hpm_counters      => hpm_counters,
            hpm_width         => hpm_width,
            registered_read   => registered_read,
            registered_events => registered_events
        )
        port map (
            i_clk         => i_clk,
            i_rst         => i_rst,
            i_events      => i_events,
            i_idx         => addr_idx,
            i_sel_inhibit => is_inhibit_addr,
            i_sel_event   => in_event_range,
            i_sel_eventh  => in_eventh_range,
            i_sel_lo      => in_lo_range,
            i_sel_hi      => in_hi_range,
            i_we          => i_we,
            i_wdata       => hpm_wdata,
            i_priv_m      => i_priv_m,
            o_rdata       => bank_rdata,
            o_ovf_irq     => o_ovf_irq
        );

    own_addr    <= idx_is_hpm and (in_event_range or in_lo_range or in_hi_range or
                                      (to_sl(ISA_SSCOFPMF) and in_eventh_range));
    is_ext_addr <= is_inhibit_addr or own_addr;

    o_known     <= own_addr;
    o_bank_read <= is_ext_addr when registered_read else '0';
    -- O registrador de saída do banco guarda o valor do endereço anterior; só vale quando o endereço atual é do banco.
    o_rdata     <= bank_rdata and (word_st'range => is_ext_addr);

end architecture rtl;
