-- ============================================================================
-- Banco de CSRs dos contadores (Zicntr)
-- ============================================================================
-- mcycle, minstret e time de 64 bits, com as metades em 0xB00 a 0xB82 e os
-- espelhos somente leitura em 0xC00 a 0xC82. mcycle soma 1 a cada ciclo,
-- minstret soma 1 a cada instrução retirada e time soma 1 a cada tick_cycles
-- ciclos, ou espelha o mtime da plataforma (time_external). mcountinhibit, que
-- este banco só lê (i_inhibit), para mcycle (bit 0) e minstret (bit 2).
--
-- o_known diz que o endereço é deste banco, e o_rdata é o valor lido (zero nos
-- outros endereços).
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.csr_addr_consts.all;
use work.word_consts.all;

entity csr_counter_bank is
    generic (
        -- Ciclos de clock do core por tick do contador time.
        tick_cycles   : positive := 50;
        -- O CSR time espelha o mtime da plataforma no lugar do contador próprio.
        time_external : boolean  := false
    );
    port (
        -- Sinal de clock do sistema.
        i_clk           : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst           : in    std_logic;
        -- Endereço de 12 bits do CSR.
        i_addr          : in    std_logic_vector(11 downto 0);
        -- Valor a gravar, já calculado pela operação CSR.
        i_wdata         : in    word_st;
        -- Efetiva a escrita de uma instrução CSR neste ciclo (sem exigir o reconhecimento do endereço).
        i_we            : in    std_logic;
        -- Bits 2 a 0 de mcountinhibit.
        i_inhibit       : in    std_logic_vector(2 downto 0);
        -- Pulso de uma instrução retirada em EX.
        i_retire        : in    std_logic;
        -- Cancela a retirada pendente, por exceção no estágio MEM.
        i_retire_cancel : in    std_logic;
        -- Segura a retirada pendente enquanto o estágio MEM está parado.
        i_retire_hold   : in    std_logic;
        -- Valor do mtime da plataforma.
        i_mtime         : in    std_logic_vector(63 downto 0);
        -- O endereço é deste banco.
        o_known         : out   std_logic;
        -- Valor lido, zero fora dos endereços deste banco.
        o_rdata         : out   word_st
    );
end entity csr_counter_bank;

architecture rtl of csr_counter_bank is

    -- Valor a gravar.
    alias new_value   : word_st is i_wdata;
    -- Bits de mcountinhibit.
    alias inhibit_reg : std_logic_vector(2 downto 0) is i_inhibit;

    -- Valor lido do contador selecionado por i_addr (zero fora dos endereços de contador).
    signal cntr_value     : word_st;
    -- Metade baixa de mcycle.
    signal mcycle_lo      : word_st;
    -- Metade alta de mcycle.
    signal mcycle_hi      : word_st;
    -- Metade baixa de minstret.
    signal minstret_lo    : word_st;
    -- Metade alta de minstret.
    signal minstret_hi    : word_st;
    -- Metade baixa de time.
    signal time_lo        : word_st;
    -- Metade alta de time.
    signal time_hi        : word_st;
    -- Pulso de tick do contador time.
    signal time_tick      : std_logic;
    -- Retirada do ciclo anterior ainda não somada em minstret (soma no ciclo seguinte, salvo cancelamento).
    signal retire_pending : std_logic;
    -- Soma em minstret neste ciclo: a retirada pendente, se um trap de MEM não a cancelou.
    signal minstret_inc   : std_logic;
    -- Metade baixa de minstret como o programa a lê: o contador mais a retirada pendente.
    signal minstret_rd_lo : word_st;
    -- Metade alta de minstret como o programa a lê: o contador mais o vai-um da retirada pendente.
    signal minstret_rd_hi : word_st;
    -- Escrita na metade baixa de mcycle.
    signal mcycle_we_lo   : std_logic;
    -- Escrita na metade alta de mcycle.
    signal mcycle_we_hi   : std_logic;
    -- Escrita na metade baixa de minstret.
    signal minstret_we_lo : std_logic;
    -- Escrita na metade alta de minstret.
    signal minstret_we_hi : std_logic;
    -- Soma de mcycle neste ciclo: sempre, salvo inibição.
    signal mcycle_inc      : std_logic;

begin

    o_rdata <= cntr_value;

    mcycle_inc     <= not inhibit_reg(0);
    -- Os endereços dos contadores de máquina são sempre conhecidos e de leitura e escrita, então a escrita não precisa
    -- do decodificador geral: a seleção sai só do endereço e do efeito de escrita (registrados, cedo) e a porta de
    -- efetivação (pipe_run e traps, tardia) entra na última camada, com fanout de quatro.
    mcycle_we_lo   <= i_we and to_sl(i_addr = ADDR_MCYCLE);
    mcycle_we_hi   <= i_we and to_sl(i_addr = ADDR_MCYCLEH);
    minstret_we_lo <= i_we and to_sl(i_addr = ADDR_MINSTRET);
    minstret_we_hi <= i_we and to_sl(i_addr = ADDR_MINSTRETH);

    o_known <= '1' when (i_addr = ADDR_MCYCLE or i_addr = ADDR_MCYCLEH or
                            i_addr = ADDR_MINSTRET or i_addr = ADDR_MINSTRETH or
                            i_addr = ADDR_CYCLE or i_addr = ADDR_CYCLEH or
                            i_addr = ADDR_TIME or i_addr = ADDR_TIMEH or
                            i_addr = ADDR_INSTRET or i_addr = ADDR_INSTRETH) else
                    '0';

    cntr_value <= mcycle_lo when (i_addr = ADDR_MCYCLE or i_addr = ADDR_CYCLE) else
                  mcycle_hi when (i_addr = ADDR_MCYCLEH or i_addr = ADDR_CYCLEH) else
                  minstret_rd_lo when (i_addr = ADDR_MINSTRET or i_addr = ADDR_INSTRET) else
                  minstret_rd_hi when (i_addr = ADDR_MINSTRETH or i_addr = ADDR_INSTRETH) else
                  time_lo when i_addr = ADDR_TIME else
                  time_hi when i_addr = ADDR_TIMEH else
                  (others => '0');

    -- mcycle soma 1 a cada ciclo de clock do core, inclusive nos ciclos de parada.
    inst_mcycle : entity work.counter64
        port map (
            i_clk   => i_clk,
            i_rst   => i_rst,
            i_inc   => mcycle_inc,
            i_we_lo => mcycle_we_lo,
            i_we_hi => mcycle_we_hi,
            i_wdata => new_value,
            o_lo    => mcycle_lo,
            o_hi    => mcycle_hi
        );

    -- A retirada de EX fica pendente até o ciclo em que o estágio MEM avança, para que um trap tomado em MEM a
    -- cancele, mesmo depois de ciclos de espera; uma escrita em minstret no mesmo ciclo descarta a retirada da
    -- própria instrução de escrita.
    proc_retire_pending_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                retire_pending <= '0';
            elsif i_retire_hold = '0' then
                retire_pending <= i_retire and (not (minstret_we_lo or minstret_we_hi));
            end if;
        end if;

    end process proc_retire_pending_proc;

    minstret_inc <= retire_pending and (not i_retire_cancel) and (not i_retire_hold) and (not inhibit_reg(2));

    -- O programa lê minstret já com a retirada pendente somada.
    minstret_rd_lo <= std_logic_vector(unsigned(minstret_lo) +
                                       unsigned'(0 => retire_pending and (not inhibit_reg(2))));
    minstret_rd_hi <= std_logic_vector(unsigned(minstret_hi) +
		                  unsigned'(0 => retire_pending and (not inhibit_reg(2)) and to_sl(minstret_lo = WORD_ALL_ONES)));

    -- minstret soma 1 a cada instrução retirada em EX, um ciclo depois da retirada e salvo cancelamento.
    inst_minstret : entity work.counter64
        port map (
            i_clk   => i_clk,
            i_rst   => i_rst,
            i_inc   => minstret_inc,
            i_we_lo => minstret_we_lo,
            i_we_hi => minstret_we_hi,
            i_wdata => new_value,
            o_lo    => minstret_lo,
            o_hi    => minstret_hi
        );

    gen_time_own : if not time_external generate
        -- Divisor que gera o tick do contador time.
        inst_time_tick : entity work.tick_divider
            generic map (
                tick_cycles => tick_cycles
            )
            port map (
                i_clk  => i_clk,
                i_rst  => i_rst,
                o_tick => time_tick
            );

        -- time soma 1 a cada tick e não aceita escrita (os endereços 0xC01 e 0xC81 são somente leitura).
        inst_time : entity work.counter64
            port map (
                i_clk   => i_clk,
                i_rst   => i_rst,
                i_inc   => time_tick,
                i_we_lo => '0',
                i_we_hi => '0',
                i_wdata => (others => '0'),
                o_lo    => time_lo,
                o_hi    => time_hi
            );

    end generate gen_time_own;

    -- O time é o sombreamento somente leitura do mtime da plataforma (seção 3.2.1 do volume privilegiado).

    gen_time_platform : if time_external generate
        time_tick <= '0';
        time_lo   <= i_mtime(word_st'range);
        time_hi   <= i_mtime(63 downto 32);
    end generate gen_time_platform;

end architecture rtl;
