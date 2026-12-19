-- ============================================================================
-- Banco de CSRs do modo máquina (Zicsr)
-- ============================================================================
-- mstatus, misa, mtvec, mscratch, mepc, mcause, mtval, mstatush, mie, mip e os
-- CSRs de identificação, com o salvamento de contexto do trap, o MRET e as
-- interrupções de máquina. Com ISA_SSCOFPMF, o bit 13 de mip (LCOFIP) e de mie
-- (LCOFIE) e a interrupção de estouro de contador.
--
-- Sem ISA_ZIHPM, os endereços de mhpmcounter3 a 31, das metades altas e de
-- mhpmevent3 a 31 são deste banco: a especificação os exige, e eles leem zero e
-- ignoram a escrita.
--
-- o_known diz que o endereço é deste banco, e o_rdata é o valor lido (zero nos
-- endereços de outro banco). A escrita chega pronta: o valor em i_wdata e a
-- efetivação em i_we.
--
-- O misa é montado bit a bit: E ou I conforme RVE, M conforme ISA_M e U conforme ISA_U.
--
-- Os campos MPP, MPRV e TW de mstatus são do banco do modo U e chegam em
-- i_mstatus_u. Com o modo corrente abaixo de M (i_user) a interrupção é
-- tomada sem olhar mstatus.MIE, e com i_irq_block (mnstatus.NMIE em '0')
-- nenhuma é tomada.
-- ============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.csr_addr_consts.all;
use work.csr_value_consts.all;
use work.irq_consts.all;
use work.byte_mask_consts.all;

entity csr_mmode_bank is
    port (
        -- Sinal de clock do sistema.
        i_clk            : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst            : in    std_logic;
        -- Endereço de 12 bits do CSR.
        i_addr           : in    std_logic_vector(11 downto 0);
        -- Valor a gravar, já calculado pela operação CSR.
        i_wdata          : in    word_st;
        -- Efetiva neste ciclo a escrita de uma instrução CSR em endereço de leitura e escrita.
        i_we             : in    std_logic;
        -- Pulso de tomada de exceção ou interrupção.
        i_trap_take      : in    std_logic;
        -- O mesmo pulso sem a exceção de desvio ou salto desalinhado, que barra as escritas.
        i_trap_early     : in    std_logic;
        -- Causa da exceção, gravada em mcause.
        i_trap_cause     : in    word_st;
        -- PC da instrução que gerou a exceção, gravado em mepc.
        i_trap_pc        : in    word_st;
        -- Valor informativo da exceção, gravado em mtval.
        i_trap_tval      : in    word_st;
        -- Pulso de retorno de exceção (MRET).
        i_mret_take      : in    std_logic;
        -- Interrupção de software de máquina (MSIP), de nível.
        i_irq_software   : in    std_logic;
        -- Interrupção de timer de máquina (MTIP), de nível.
        i_irq_timer      : in    std_logic;
        -- Interrupção externa de máquina (MEIP), de nível.
        i_irq_external   : in    std_logic;
        -- Pedido de interrupção de estouro dos contadores de eventos ('0' sem Sscofpmf).
        i_ovf_irq        : in    std_logic;
        -- MPP, MPRV e TW de mstatus, do banco do modo U (sem ele, MPP = "11").
        i_mstatus_u      : in    word_st    := std_logic_vector(to_unsigned(16#1800#, XLEN));
        -- O modo corrente é o U.
        i_user           : in    std_logic := '0';
        -- As interrupções estão todas mascaradas (mnstatus.NMIE em '0').
        i_irq_block      : in    std_logic := '0';
        -- O endereço é deste banco.
        o_known          : out   std_logic;
        -- Valor lido combinacionalmente, zero fora dos endereços deste banco.
        o_rdata          : out   word_st;
        -- BASE de mtvec.
        o_mtvec          : out   word_st;
        -- Modo de mtvec: '1' é o vetorado.
        o_mtvec_vectored : out   std_logic;
        -- Endereço de retorno em mepc.
        o_mepc           : out   word_st;
        -- Há interrupção pendente e habilitada em mie.
        o_irq_pending    : out   std_logic;
        -- Há interrupção a tomar: pendente, habilitada e com mstatus.MIE em '1' ou o modo abaixo de M.
        o_irq_take       : out   std_logic;
        -- Código de mcause da interrupção de maior prioridade pendente.
        o_irq_cause      : out   word_st
    );
end entity csr_mmode_bank;

architecture rtl of csr_mmode_bank is

    -- Escrita efetiva de uma instrução CSR.
    alias csr_write_valid : std_logic is i_we;
    -- Valor a gravar.
    alias new_value       : word_st is i_wdata;
    -- Pedido de interrupção de estouro.
    alias ovf_irq         : std_logic is i_ovf_irq;

    -- Bit MIE (bit 3) armazenado no registrador mstatus.
    signal mstatus_mie  : std_logic;
    -- Bit MPIE (bit 7) armazenado no registrador mstatus.
    signal mstatus_mpie : std_logic;
    -- Valor registrado de BASE no CSR mtvec (bits 31 a 2; os dois bits baixos são sempre zero).
    signal mtvec_reg    : word_st;
    -- Modo registrado de mtvec ('1' é o vetorado; sempre '0' sem PRIV_M_INTERRUPTS).
    signal mtvec_mode   : std_logic;
    -- Palavra de mtvec como o programa a lê: BASE e o modo no bit 0.
    signal mtvec_value  : word_st;
    -- Valor registrado do CSR mscratch.
    signal mscratch_reg : word_st;
    -- Valor registrado do CSR mepc.
    signal mepc_reg     : word_st;
    -- Valor registrado do CSR mcause.
    signal mcause_reg   : word_st;
    -- Valor registrado do CSR mtval.
    signal mtval_reg    : word_st;
    -- Palavra completa de 32 bits montada a partir dos campos de mstatus (MPP, MPRV, TW, MPIE, MIE).
    signal mstatus_value    : word_st;
    -- MIE e MPIE nas posições deles em mstatus.
    signal mstatus_bits     : word_st;
    -- As interrupções de máquina estão habilitadas de forma global neste ciclo.
    signal irq_global       : std_logic;
    -- Valor lido do misa, conforme as extensões do perfil.
    signal misa_value       : word_st;
    -- Bit LCOFIP de mip.
    signal lcofip          : std_logic;
    -- Bit LCOFIE de mie.
    signal lcofie          : std_logic;
    -- Habilitação de escrita em LCOFIP: o pedido de estouro ou a escrita em mip.
    signal lcofip_we       : std_logic;
    -- Próximo valor de LCOFIP: o pedido de estouro põe '1' e a escrita traz o bit 13.
    signal lcofip_nxt      : std_logic;
    -- Interrupção de estouro pendente e habilitada em mie.
    signal lcofi_pend      : std_logic;
    -- Há alguma interrupção pendente e habilitada em mie (as três de sempre e a de estouro).
    signal any_pend        : std_logic;
    -- Valor das três portas de interrupção na ordem software, timer e externa (zero sem PRIV_M_INTERRUPTS).
    signal irq_in     : std_logic_vector(IRQ_COUNT - 1 downto 0);
    -- Valor registrado das máscaras MSIE, MTIE e MEIE na mesma ordem.
    signal irq_en_reg : std_logic_vector(IRQ_COUNT - 1 downto 0);
    -- Próximo valor das máscaras, tirado do valor escrito.
    signal irq_en_nxt : std_logic_vector(IRQ_COUNT - 1 downto 0);
    -- Habilitação de escrita em mie.
    signal irq_en_we  : std_logic;
    -- Palavra de mip como o programa a lê.
    signal mip_value  : word_st;
    -- Palavra de mie como o programa a lê.
    signal mie_value  : word_st;
    -- Sinais de habilitação e próximo valor para os flip-flops de mstatus (MIE e MPIE).
    signal mie_we   : std_logic;
    -- Próximo bit a ser gravado em mstatus_mie.
    signal mie_nxt  : std_logic;
    -- Habilitação de escrita do bit mstatus_mpie.
    signal mpie_we  : std_logic;
    -- Próximo bit a ser gravado em mstatus_mpie.
    signal mpie_nxt : std_logic;
    -- Sinais de habilitação e próximo valor para os registradores CSR de 32 bits.
    signal mtvec_we       : std_logic;
    -- Próximo valor alinhado para escrita em mtvec.
    signal mtvec_nxt      : word_st;
    -- Modo vetorado pedido pela escrita em mtvec (bit 0 do valor escrito, só com PRIV_M_INTERRUPTS).
    signal mtvec_mode_nxt : std_logic;
    -- Bits 5 a 2 de BASE como serão gravados: zero no modo vetorado (alinhamento de 64 bytes).
    signal mtvec_base_low : std_logic_vector(3 downto 0);
    -- Interrupções pendentes e habilitadas em mie, na ordem software, timer e externa.
    signal irq_pend_vec   : std_logic_vector(IRQ_COUNT - 1 downto 0);
    -- Habilitação de escrita em mscratch.
    signal mscratch_we    : std_logic;
    -- Um trap foi tomado no ciclo anterior: mepc, mcause e mtval gravam o que os registradores de trap guardaram.
    signal trap_q         : std_logic;
    -- PC da instrução do trap do ciclo anterior.
    signal trap_pc_q      : word_st;
    -- Causa do trap do ciclo anterior.
    signal trap_cause_q   : word_st;
    -- Valor de falha do trap do ciclo anterior.
    signal trap_tval_q    : word_st;
    -- Habilitação de escrita em mepc (por trap ou instrução CSR).
    signal mepc_we        : std_logic;
    -- Endereço a gravar em mepc, antes do alinhamento.
    signal mepc_src       : word_st;
    -- Bit 1 gravado em mepc.
    signal mepc_bit1      : std_logic;
    -- Próximo valor alinhado para escrita em mepc.
    signal mepc_nxt       : word_st;
    -- Habilitação de escrita em mcause (por trap ou instrução CSR).
    signal mcause_we      : std_logic;
    -- Próximo valor para escrita em mcause.
    signal mcause_nxt     : word_st;
    -- Habilitação de escrita em mtval (por trap ou instrução CSR).
    signal mtval_we       : std_logic;
    -- Próximo valor para escrita em mtval.
    signal mtval_nxt      : word_st;
    -- O endereço é de um contador de eventos ou seletor que este hart só tem como zero (sem ISA_ZIHPM).
    signal hpm_zero_addr  : std_logic;
    -- O endereço é de um dos CSRs que este banco guarda ou tem como valor fixo.
    signal base_known     : std_logic;

begin

    -- misa: cada bit sai da constante da sua extensão.
    misa_value <= misa_word(RVE);

    -- Montagem da palavra mstatus: MIE e MPIE daqui, MPP, MPRV e TW do banco do modo U.
    mstatus_bits  <= (7 => mstatus_mpie, 3 => mstatus_mie, others => '0');
    mstatus_value <= mstatus_bits or i_mstatus_u;

    -- Seleção combinacional de leitura do CSR.
    with i_addr select o_rdata <=
        mstatus_value when ADDR_MSTATUS,
        misa_value when ADDR_MISA,
        mtvec_value when ADDR_MTVEC,
        mscratch_reg when ADDR_MSCRATCH,
        mepc_reg when ADDR_MEPC,
        mcause_reg when ADDR_MCAUSE,
        mtval_reg when ADDR_MTVAL,
        mie_value when ADDR_MIE,
        mip_value when ADDR_MIP,
        (others => '0') when others;

    hpm_zero_addr <= to_sl(not ISA_ZIHPM and unsigned(i_addr(4 downto 0)) >= HPM_FIRST_INDEX and
                           (i_addr(11 downto 5) = RANGE_MHPMEVENT or i_addr(11 downto 5) = RANGE_MHPMCOUNTER or
                               i_addr(11 downto 5) = RANGE_MHPMCOUNTERH));
    o_known       <= base_known or hpm_zero_addr;

    with i_addr select base_known <=
        '1' when ADDR_MSTATUS | ADDR_MISA | ADDR_MIE | ADDR_MTVEC | ADDR_MSTATUSH |
        ADDR_MSCRATCH | ADDR_MEPC | ADDR_MCAUSE | ADDR_MTVAL | ADDR_MIP |
        ADDR_MVENDORID | ADDR_MARCHID | ADDR_MIMPID | ADDR_MHARTID | ADDR_MCONFIGPTR,
        '0' when others;

    o_mtvec          <= mtvec_reg((XLEN - 1) downto 2) & BYTE_OFFSET_0;
    o_mtvec_vectored <= mtvec_mode;
    o_mepc           <= mepc_reg;

    -- Controle de atualização de mstatus.MIE e mstatus.MPIE (prioridade: trap_take > mret_take > escrita CSR).
    mie_we  <= '1' when (i_trap_take = '1' or i_mret_take = '1' or
                            (csr_write_valid = '1' and i_addr = ADDR_MSTATUS)) else
               '0';
    mie_nxt <= '0' when i_trap_take = '1' else
               mstatus_mpie when i_mret_take = '1' else
               new_value(3);

    mpie_we  <= mie_we;
    mpie_nxt <= mstatus_mie when i_trap_take = '1' else
                '1' when i_mret_take = '1' else
                new_value(7);

    -- Controle de atualização dos CSRs de 32 bits.
    mtvec_we       <= '1' when (csr_write_valid = '1' and i_addr = ADDR_MTVEC and i_trap_early = '0' and
                                   i_mret_take = '0') else
                      '0';
    mtvec_mode_nxt <= new_value(0) when PRIV_M_INTERRUPTS else '0';
    mtvec_base_low <= (others => '0') when mtvec_mode_nxt = '1' else new_value(5 downto 2);
    mtvec_nxt      <= new_value((XLEN - 1) downto 6) & mtvec_base_low & BYTE_OFFSET_0;
    mtvec_value    <= mtvec_reg((XLEN - 1) downto 2) & '0' & mtvec_mode;

    mscratch_we <= '1' when (csr_write_valid = '1' and i_addr = ADDR_MSCRATCH and i_trap_early = '0' and
                                i_mret_take = '0') else
                   '0';

    mepc_we  <= '1' when (trap_q = '1' or
                             (csr_write_valid = '1' and i_addr = ADDR_MEPC and i_mret_take = '0')) else
                '0';
    mepc_src <= trap_pc_q when trap_q = '1' else new_value;
    -- Com instruções de 16 bits (IALIGN 16) o bit 1 do mepc é gravável; o bit 0 é sempre zero.
    mepc_bit1 <= mepc_src(1) when ISA_ZCA else '0';
    mepc_nxt <= mepc_src((XLEN - 1) downto 2) & mepc_bit1 & '0';

    mcause_we  <= '1' when (trap_q = '1' or
                               (csr_write_valid = '1' and i_addr = ADDR_MCAUSE and i_mret_take = '0')) else
                  '0';
    mcause_nxt <= trap_cause_q when trap_q = '1' else new_value;

    mtval_we  <= '1' when (trap_q = '1' or
                              (csr_write_valid = '1' and i_addr = ADDR_MTVAL and i_mret_take = '0')) else
                 '0';
    mtval_nxt <= trap_tval_q when trap_q = '1' else new_value;

    inst_trap_ff : entity work.flip_flop
        port map (
            i_d      => i_trap_take,
            o_d      => trap_q,
            i_enable => '1',
            i_clk    => i_clk,
            i_rst    => i_rst
        );

    inst_trap_pc_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => '1',
            i_d      => i_trap_pc,
            o_d      => trap_pc_q
        );

    inst_trap_cause_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => '1',
            i_d      => i_trap_cause,
            o_d      => trap_cause_q
        );

    inst_trap_tval_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => '1',
            i_d      => i_trap_tval,
            o_d      => trap_tval_q
        );

    -- Interrupções de máquina: mip espelha as portas, mie guarda as máscaras.
    irq_in <= (i_irq_external & i_irq_timer & i_irq_software) when PRIV_M_INTERRUPTS else (others => '0');

    mip_value <=
    (
        IRQ_BIT_LCOFI    => lcofip,
        IRQ_BIT_EXTERNAL => irq_in(IRQ_IDX_EXTERNAL),
        IRQ_BIT_TIMER    => irq_in(IRQ_IDX_TIMER),
        IRQ_BIT_SOFTWARE => irq_in(IRQ_IDX_SOFTWARE),
        others           => '0'
    );
    mie_value <=
    (
        IRQ_BIT_LCOFI    => lcofie,
        IRQ_BIT_EXTERNAL => irq_en_reg(IRQ_IDX_EXTERNAL),
        IRQ_BIT_TIMER    => irq_en_reg(IRQ_IDX_TIMER),
        IRQ_BIT_SOFTWARE => irq_en_reg(IRQ_IDX_SOFTWARE),
        others           => '0'
    );

    irq_en_nxt(IRQ_IDX_EXTERNAL) <= new_value(IRQ_BIT_EXTERNAL);
    irq_en_nxt(IRQ_IDX_TIMER)    <= new_value(IRQ_BIT_TIMER);
    irq_en_nxt(IRQ_IDX_SOFTWARE) <= new_value(IRQ_BIT_SOFTWARE);

    irq_pend_vec  <= irq_in and irq_en_reg;
    any_pend      <= '1' when (irq_pend_vec /= (IRQ_COUNT - 1 downto 0 => '0') or lcofi_pend = '1') else '0';
    o_irq_pending <= any_pend;
    irq_global    <= (mstatus_mie or i_user) and (not i_irq_block);
    o_irq_take    <= irq_global when any_pend = '1' else '0';
    -- Prioridade do manual (3.1.9): externa, software, timer e, por último, o estouro de contador.
    o_irq_cause   <= CAUSE_IRQ_EXTERNAL when irq_pend_vec(IRQ_IDX_EXTERNAL) = '1' else
                     CAUSE_IRQ_SOFTWARE when irq_pend_vec(IRQ_IDX_SOFTWARE) = '1' else
                     CAUSE_IRQ_LCOFI when (lcofi_pend = '1' and irq_pend_vec(IRQ_IDX_TIMER) = '0') else
                     CAUSE_IRQ_TIMER;

    gen_irq : if PRIV_M_INTERRUPTS generate
        irq_en_we <= '1' when (csr_write_valid = '1' and i_addr = ADDR_MIE and i_trap_early = '0' and
                                  i_mret_take = '0') else
                     '0';

        inst_irq_en_reg : entity work.generic_register
            generic map (
                data_width => IRQ_COUNT
            )
            port map (
                i_clk    => i_clk,
                i_rst    => i_rst,
                i_enable => irq_en_we,
                i_d      => irq_en_nxt,
                o_d      => irq_en_reg
            );

    end generate gen_irq;

    gen_no_irq : if not PRIV_M_INTERRUPTS generate
        irq_en_we  <= '0';
        irq_en_reg <= (others => '0');
    end generate gen_no_irq;

    -- Interrupção de estouro de contador (Sscofpmf): LCOFIP pega com o pedido do banco de contadores e a escrita em mip
    -- o altera quando não há pedido no mesmo ciclo; LCOFIE guarda o bit 13 escrito em mie.

    gen_lcofi : if ISA_SSCOFPMF generate
        lcofip_we  <= ovf_irq or
                      (csr_write_valid and to_sl(i_addr = ADDR_MIP) and (not i_trap_early) and (not i_mret_take));
        lcofip_nxt <= ovf_irq or new_value(IRQ_BIT_LCOFI);

        inst_lcofip : entity work.flip_flop
            port map (
                i_d      => lcofip_nxt,
                o_d      => lcofip,
                i_enable => lcofip_we,
                i_clk    => i_clk,
                i_rst    => i_rst
            );

        inst_lcofie : entity work.flip_flop
            port map (
                i_d      => new_value(IRQ_BIT_LCOFI),
                o_d      => lcofie,
                i_enable => irq_en_we,
                i_clk    => i_clk,
                i_rst    => i_rst
            );

        lcofi_pend <= lcofip and lcofie;
    end generate gen_lcofi;

    gen_no_lcofi : if not ISA_SSCOFPMF generate
        lcofip_we  <= '0';
        lcofip_nxt <= '0';
        lcofip     <= '0';
        lcofie     <= '0';
        lcofi_pend <= '0';
    end generate gen_no_lcofi;

    -- O modo de mtvec só existe com interrupções: sem elas MODE lê sempre zero.

    gen_mtvec_mode : if PRIV_M_INTERRUPTS generate

        inst_mtvec_mode_ff : entity work.flip_flop
            port map (
                i_d      => mtvec_mode_nxt,
                o_d      => mtvec_mode,
                i_enable => mtvec_we,
                i_clk    => i_clk,
                i_rst    => i_rst
            );

    end generate gen_mtvec_mode;

    gen_no_mtvec_mode : if not PRIV_M_INTERRUPTS generate
        mtvec_mode <= '0';
    end generate gen_no_mtvec_mode;

    inst_mstatus_mie_ff : entity work.flip_flop
        port map (
            i_d      => mie_nxt,
            o_d      => mstatus_mie,
            i_enable => mie_we,
            i_clk    => i_clk,
            i_rst    => i_rst
        );

    inst_mstatus_mpie_ff : entity work.flip_flop
        port map (
            i_d      => mpie_nxt,
            o_d      => mstatus_mpie,
            i_enable => mpie_we,
            i_clk    => i_clk,
            i_rst    => i_rst
        );

    inst_mtvec_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => mtvec_we,
            i_d      => mtvec_nxt,
            o_d      => mtvec_reg
        );

    inst_mscratch_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => mscratch_we,
            i_d      => new_value,
            o_d      => mscratch_reg
        );

    inst_mepc_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => mepc_we,
            i_d      => mepc_nxt,
            o_d      => mepc_reg
        );

    inst_mcause_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => mcause_we,
            i_d      => mcause_nxt,
            o_d      => mcause_reg
        );

    inst_mtval_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => mtval_we,
            i_d      => mtval_nxt,
            o_d      => mtval_reg
        );

end architecture rtl;
