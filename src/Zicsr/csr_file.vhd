-- =============================================================================
-- Banco de registradores de controle e estado (CSRs) do Modo Máquina (Extensão Zicsr)
--
-- Implementa a leitura combinacional (o_rdata) e a atualização atômica dos CSRs
-- do modo máquina (M-mode) no estágio EX quando i_commit = '1':
--   - Operações suportadas via i_op (funct3):
--     * CSRRW / CSRRWI (bits [1:0] = "01"): escrita direta (new = i_wdata)
--     * CSRRS / CSRRSI (bits [1:0] = "10"): set de bits (new = old or i_wdata)
--     * CSRRC / CSRRCI (bits [1:0] = "11"): clear de bits (new = old and not i_wdata)
--     Nas operações RS e RC, quando i_src_zero = '1' (rs1 = x0 ou zimm = 0),
--     nenhuma escrita efetiva é realizada.
--   - Tratamento de Trap (i_trap_take = '1'): copia MIE para MPIE e zera MIE no
--     mesmo ciclo e guarda a causa, o PC e o valor de falha em registradores de
--     trap, que gravam mepc, mcause e mtval no ciclo seguinte. A instrução que
--     entra em EX nesse ciclo é uma bolha, então nenhuma leitura de CSR nem outra
--     escrita em mepc, mcause ou mtval cai entre os dois ciclos, e a gravação
--     fica fora do caminho da ULA, de onde vem o valor de falha.
--   - Retorno de Trap (i_mret_take = '1'): restaura MIE a partir de MPIE e
--     define MPIE = '1'.
--   - Endereços de CSR inexistentes ou tentativas de escrita efetiva em CSRs
--     somente-leitura (bits [11:10] = "11") assertem o_illegal = '1'.
--   - O misa anuncia RV32I (RV32E quando RVE = true) e, quando ISA_M = true, a
--     extensão M.
--   - Com PRIV_M_INTERRUPTS = true, mip e mie funcionam: mip (0x344) é somente leitura e
--     espelha as portas i_irq_software (bit 3, MSIP), i_irq_timer (bit 7, MTIP) e
--     i_irq_external (bit 11, MEIP), e mie (0x304) guarda os bits 3, 7 e 11 (MSIE, MTIE e
--     MEIE); os demais bits dos dois leem zero e ignoram a escrita, e a escrita em mip não
--     gera exceção. o_irq_pending vale '1' quando algum bit de mip e o de mie estão
--     ambos em '1', sem considerar mstatus.MIE. Sem PRIV_M_INTERRUPTS as portas são
--     ignoradas e mie e mip leem zero e ignoram a escrita.
--   - A condição de tomada de interrupção é o_irq_take = mstatus.MIE e o_irq_pending. Com
--     mais de uma pendente, o_irq_cause escolhe a de maior prioridade: externa (causa 11),
--     software (causa 3) e timer (causa 7), no formato de mcause (bit 31 em '1').
--   - mtvec (0x305) tem BASE nos bits 31 a 2 e MODE no bit 0: '0' é o modo direto e '1' o
--     vetorado, que só existe com PRIV_M_INTERRUPTS (sem ele o bit 0 lê zero). O bit 1 lê
--     zero (os modos 2 e 3 são reservados). No modo vetorado a BASE tem alinhamento de 64
--     bytes (os bits 5 a 2 leem zero), para que BASE + 4 x causa seja um OR de bits.
--     o_mtvec entrega a BASE (bits 1 e 0 em zero) e o_mtvec_vectored o MODE.
--   - Com ISA_ZICNTR = true, os contadores mcycle, minstret e time de 64 bits
--     (metades baixa e alta) respondem em 0xB00 a 0xB82 e 0xC00 a 0xC82. mcycle
--     soma 1 a cada ciclo, minstret soma 1 a cada pulso de i_retire e time soma 1
--     a cada tick_cycles ciclos. mcycle e minstret aceitam escrita; cycle, time e
--     instret (0xC00 a 0xC82) são somente leitura. Sem ISA_ZICNTR esses endereços
--     são inexistentes.
--   - Com ISA_ZIHPM = true, a extensão Zihpm define os 29 contadores de eventos de
--     índice 3 a 31: mhpmcounterK em 0xB00 + K, a metade alta em 0xB80 + K, os
--     espelhos somente leitura em 0xC00 + K e 0xC80 + K e o seletor de evento
--     mhpmeventK em 0x320 + K (4 bits; o código escolhe um bit de i_events, e o
--     código 0 não conta). Os 29 endereços existem sempre; os hpm_counters primeiros
--     (índices 3 a 2 + hpm_counters) têm contador de hpm_width bits, que soma 1 a cada
--     ciclo em que o evento escolhido vale '1' em i_events, e os demais leem zero e
--     ignoram a escrita, sem exceção. Os endereços do banco são decodificados pelos
--     7 bits altos (a faixa) e pelos 5 bits baixos (o índice). Sem ISA_ZIHPM esses
--     endereços são inexistentes.
--   - Com ISA_SSCOFPMF = true (e ISA_ZIHPM e PRIV_M_INTERRUPTS), a extensão Sscofpmf acrescenta os seletores
--     mhpmeventNh (0x720 + N) com os bits OF (31) e MINH (30) de cada contador de eventos, a interrupção de
--     estouro de contador (LCOFI, causa 13) e os bits 13 de mip (LCOFIP, de leitura e escrita) e de mie (LCOFIE).
--     Um contador que estoura com OF em '0' põe OF em '1' e LCOFIP em '1'; o programa limpa os dois por escrita.
--     LCOFI tem a menor prioridade, depois de externa, software e timer, e o modo vetorado a leva a BASE + 52.
--     Sem a extensão os endereços de mhpmeventNh são inexistentes e o bit 13 de mip e de mie lê zero.
--   - O registrador mcountinhibit (0x320) existe com ISA_ZICNTR ou ISA_ZIHPM: o bit 0
--     inibe mcycle, o bit 2 inibe minstret e os bits de 3 a 2 + hpm_counters inibem os
--     contadores de eventos; os demais bits leem zero e ignoram a escrita (o time não
--     é inibível). Um contador inibido mantém o valor e continua legível e gravável.
--
-- Todos os registradores de estado utilizam instâncias estruturais de
-- generic_register e flip_flop.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.csr_addr_consts.all;
use work.csr_event_consts.all;
use work.csr_value_consts.all;
use work.irq_consts.all;
use work.byte_mask_consts.all;
use work.word_consts.all;

entity csr_file is
    generic (
        -- Ciclos de clock do core por tick do contador time (50 dá 1 MHz a 50 MHz).
        tick_cycles         : positive                            := 50;
        -- Quantidade de contadores de eventos reais da extensão Zihpm, de índices 3 a 2 + hpm_counters; os outros leem
        -- zero.
        hpm_counters        : natural range 0 to HPM_MAX_COUNTERS := HPM_MAX_COUNTERS;
        -- Largura em bits de cada contador de eventos real (0 a 64).
        hpm_width           : natural range 0 to 64               := 64;
        -- O CSR time espelha o mtime que a plataforma entrega em i_mtime (o CLINT), no lugar do contador próprio.
        time_external       : boolean                             := false;
        -- O valor lido de qualquer CSR sai de um registrador e vale um ciclo depois (o_bank_read pede a espera): o
        -- caminho dos contadores e da seleção de leitura não chega ao resultado de EX nem à escrita no mesmo ciclo. O
        -- reconhecimento do endereço (o_illegal e a habilitação de escrita) também sai de um registrador, então
        -- o_illegal só vale a partir do segundo ciclo com o mesmo i_addr.
        registered_rdata : boolean                             := false;
        -- A leitura do banco do Zihpm sai de um registrador: o_bank_read avisa que o endereço é do banco e que o valor
        -- lido só vale um ciclo depois de o endereço aparecer.
        hpm_registered_read : boolean                             := false;
        -- O vetor de eventos do Zihpm é registrado: a contagem chega um ciclo depois do evento.
        hpm_registered_events : boolean                           := false
    );
    port (
        -- Sinal de clock do sistema.
        i_clk            : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst            : in    std_logic;
        -- Habilita a efetivação da escrita de instrução CSR válida no estágio EX.
        i_commit         : in    std_logic;
        -- Endereço de 12 bits do registrador CSR (extraído de instr[31:20]).
        i_addr           : in    std_logic_vector(11 downto 0);
        -- Código funct3 que seleciona o modo da operação CSR (RW, RS, RC).
        i_op             : in    funct3_st;
        -- Dado de 32 bits de entrada para escrita/modificação (rs1 ou imediato zimm).
        i_wdata          : in    word_st;
        -- Indica que o campo fonte rs1/zimm é igual a zero (inibe escrita em RS/RC).
        i_src_zero       : in    std_logic;
        -- Valor atual (antigo) de 32 bits lido combinacionalmente do CSR selecionado.
        o_rdata          : out   word_st;
        -- O endereço é do banco do Zihpm e a leitura registrada (hpm_registered_read) vale um ciclo depois.
        o_bank_read      : out   std_logic;
        -- Indica acesso a endereço CSR não implementado ou escrita em CSR somente-leitura.
        o_illegal        : out   std_logic;
        -- Pulso que comanda o salvamento de contexto de exceção síncrona no modo máquina.
        i_trap_take      : in    std_logic                                         := '0';
        -- O mesmo pulso sem a exceção de desvio ou salto desalinhado, que chega tarde: só ele barra as escritas dos
        -- contadores e dos registradores de CSR, porque uma instrução CSR nunca toma desvio.
        i_trap_early     : in    std_logic                                         := '0';
        -- Código da causa da exceção a ser gravado em mcause.
        i_trap_cause     : in    word_st                                            := (others => '0');
        -- Endereço PC da instrução que gerou a exceção a ser gravado em mepc.
        i_trap_pc        : in    word_st                                            := (others => '0');
        -- Valor informativo de falha (endereço desalinhado ou zero) a ser gravado em mtval.
        i_trap_tval      : in    word_st                                            := (others => '0');
        -- Pulso que comanda a execução do retorno de exceção (MRET).
        i_mret_take      : in    std_logic                                         := '0';
        -- Pulso de um ciclo: uma instrução foi retirada em EX (incrementa minstret no ciclo seguinte).
        i_retire         : in    std_logic                                         := '0';
        -- Cancela a retirada pendente: a instrução gerou exceção no estágio MEM e não conta em minstret.
        i_retire_cancel  : in    std_logic                                         := '0';
        -- Segura a retirada pendente enquanto o estágio MEM está parado, até o ciclo em que ele avança, para que uma
        -- exceção que chega depois de ciclos de espera (o erro da porta externa) ainda a cancele.
        i_retire_hold    : in    std_logic                                         := '0';
        -- Vetor de eventos: o bit K vale '1' nos ciclos em que o evento de código K ocorre (o bit 0 é ignorado).
        i_events         : in    std_logic_vector(EVENT_VECTOR_WIDTH - 1 downto 0) := (others => '0');
        -- Endereço base do tratador de traps armazenado no registrador mtvec.
        o_mtvec          : out   word_st;
        -- Endereço de retorno de exceção armazenado no registrador mepc.
        o_mepc           : out   word_st;
        -- Valor de 64 bits do mtime da plataforma, que time e timeh espelham quando time_external = true.
        i_mtime          : in    std_logic_vector(63 downto 0)                     := (others => '0');
        -- Interrupção de software de máquina (MSIP), de nível, no domínio de clock do core.
        i_irq_software   : in    std_logic                                         := '0';
        -- Interrupção de timer de máquina (MTIP), de nível, no domínio de clock do core.
        i_irq_timer      : in    std_logic                                         := '0';
        -- Interrupção externa de máquina (MEIP), de nível, no domínio de clock do core.
        i_irq_external   : in    std_logic                                         := '0';
        -- Há interrupção pendente e habilitada em mie, sem considerar mstatus.MIE ('0' sem PRIV_M_INTERRUPTS).
        o_irq_pending    : out   std_logic;
        -- Há interrupção a tomar: pendente, habilitada em mie e com mstatus.MIE em '1' ('0' sem PRIV_M_INTERRUPTS).
        o_irq_take       : out   std_logic;
        -- Código de mcause da interrupção de maior prioridade pendente (externa, software e timer).
        o_irq_cause      : out   word_st;
        -- Modo de mtvec: '1' é o vetorado (interrupção vai a BASE + 4 x causa), '0' o direto.
        o_mtvec_vectored : out   std_logic
    );
end entity csr_file;

architecture rtl of csr_file is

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

    -- Palavra completa de 32 bits montada a partir dos campos de mstatus (MPP = "11", MPIE, MIE).
    signal mstatus_value    : word_st;
    -- Valor lido do misa, conforme as extensões do perfil.
    signal misa_value       : word_st;
    -- Valor lido combinacionalmente do CSR selecionado por i_addr.
    signal old_value        : word_st;
    -- Leitura do endereço fora do banco do Zihpm e do mcountinhibit (esses chegam por ext_value).
    signal direct_value : word_st;
    -- A mesma leitura, registrada (registered_rdata).
    signal direct_q : word_st := (others => '0');
    -- O endereço pede a espera da leitura registrada do banco.
    signal bank_read_req : std_logic;
    -- Novo valor calculado para escrita pela operação CSR (RW, RS ou RC).
    signal new_value        : word_st;
    -- Dado de escrita do banco do Zihpm: a modificação sobre a leitura do próprio banco.
    signal hpm_wdata        : word_st;
    -- Indica se o endereço i_addr corresponde a um CSR reconhecido pelo hardware.
    signal is_known_addr    : std_logic;
    -- O mesmo, como a ilegalidade e a escrita o usam: registrado com registered_rdata.
    signal known_use        : std_logic;
    -- is_known_addr capturado na borda anterior (registered_rdata).
    signal known_q          : std_logic := '0';
    -- Indica se o endereço i_addr pertence à faixa somente-leitura (bits [11:10] = "11").
    signal is_read_only     : std_logic;
    -- Indica se a instrução CSR produz efeito de escrita (CSRRW ou fonte não nula).
    signal has_write_effect : std_logic;
    -- Indica que uma escrita normal de instrução CSR deve ser efetivada neste ciclo.
    signal csr_write_valid  : std_logic;

    -- Indica que i_addr é um endereço de contador da extensão Zicntr e o perfil a inclui.
    signal is_cntr_addr   : std_logic;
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
    -- Escrita de instrução CSR no banco do Zihpm: sem trap nem mret no ciclo e em endereço de leitura e escrita.
    signal hpm_we         : std_logic;
    -- Porta tardia de efetivação das escritas nos contadores: instrução válida em EX, sem trap nem mret no ciclo.
    signal cntr_gate      : std_logic;
    -- Escrita na metade baixa de mcycle.
    signal mcycle_we_lo   : std_logic;
    -- Escrita na metade alta de mcycle.
    signal mcycle_we_hi   : std_logic;
    -- Escrita na metade baixa de minstret.
    signal minstret_we_lo : std_logic;
    -- Escrita na metade alta de minstret.
    signal minstret_we_hi : std_logic;

    -- Bits de mcountinhibit de mcycle (0) e minstret (2) que aceitam escrita, quando há Zicntr.

    function inhibit_mask return std_logic_vector is
    begin

        if ISA_ZICNTR then
            return "101";
        end if;

        return "000";

    end function inhibit_mask;

    -- Valor registrado dos bits 2 a 0 de mcountinhibit (só os bits do mask podem valer '1').
    signal inhibit_reg     : std_logic_vector(2 downto 0);
    -- Habilitação de escrita nos bits 2 a 0 de mcountinhibit.
    signal inhibit_we      : std_logic;
    -- Soma de mcycle neste ciclo: sempre, salvo inibição.
    signal mcycle_inc      : std_logic;
    -- Próximo valor dos bits 2 a 0 de mcountinhibit: o escrito, só nos bits que aceitam escrita.
    signal inhibit_nxt     : std_logic_vector(2 downto 0);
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
    -- Pedido de interrupção de estouro que o banco de contadores de eventos gera ('0' sem Sscofpmf).
    signal ovf_irq         : std_logic;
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
    -- O endereço está numa faixa de metades baixas (de máquina ou espelho).
    signal in_lo_range     : std_logic;
    -- O endereço está numa faixa de metades altas (de máquina ou espelho).
    signal in_hi_range     : std_logic;
    -- O endereço é o de mcountinhibit (faixa dos seletores de evento, índice 0).
    signal is_inhibit_addr : std_logic;
    -- Indica que i_addr é um endereço da extensão Zihpm ou de mcountinhibit e o perfil o inclui.
    signal is_ext_addr     : std_logic;
    -- Valor lido do CSR da extensão Zihpm ou de mcountinhibit selecionado por i_addr (zero nos outros).
    signal ext_value       : word_st;
    -- Valor lido pelo banco de contadores de eventos (zero fora dele).
    signal bank_rdata      : word_st;
    -- Bits 2 a 0 de mcountinhibit como o programa os lê (zero fora do endereço).
    signal inhibit_word    : word_st;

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

begin

    -- Montagem da palavra mstatus: MPP (bits [12:11]) fixo em "11" (Machine Mode).
    misa_value <= MISA_E_WITH_M when (RVE and ISA_M) else
                  MISA_E_BASE when RVE else
                  MISA_WITH_M when ISA_M else
                  MISA_BASE;

    mstatus_value <= (12 => '1', 11 => '1', 7 => mstatus_mpie, 3 => mstatus_mie, others => '0');

    -- Seleção combinacional de leitura do CSR.
    with i_addr select direct_value <=
        mstatus_value when ADDR_MSTATUS,
        misa_value when ADDR_MISA,
        mtvec_value when ADDR_MTVEC,
        mscratch_reg when ADDR_MSCRATCH,
        mepc_reg when ADDR_MEPC,
        mcause_reg when ADDR_MCAUSE,
        mtval_reg when ADDR_MTVAL,
        mie_value when ADDR_MIE,
        mip_value when ADDR_MIP,
        cntr_value when others;

    gen_rdata_comb : if not registered_rdata generate
        old_value <= direct_value or ext_value;
        known_use <= is_known_addr;
    end generate gen_rdata_comb;

    gen_rdata_reg : if registered_rdata generate
    begin

        -- Dado sem reset: só é usado no ciclo seguinte à captura, durante a espera.
        proc_direct_reg : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                direct_q <= direct_value;
            end if;

        end process proc_direct_reg;

        old_value <= direct_q or ext_value;

        -- Toda instrução CSR espera um ciclo com o endereço parado, então o reconhecimento do endereço também sai de um
        -- registrador: a comparação do endereço não segue pelo detector de trap até a escrita dos contadores.
        proc_known_reg : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                known_q <= is_known_addr;
            end if;

        end process proc_known_reg;

        known_use <= known_q;

    end generate gen_rdata_reg;

    o_bank_read <= '1' when registered_rdata else bank_read_req;

    with i_addr select is_known_addr <=
        '1' when ADDR_MSTATUS | ADDR_MISA | ADDR_MIE | ADDR_MTVEC | ADDR_MSTATUSH |
        ADDR_MSCRATCH | ADDR_MEPC | ADDR_MCAUSE | ADDR_MTVAL | ADDR_MIP |
        ADDR_MVENDORID | ADDR_MARCHID | ADDR_MIMPID | ADDR_MHARTID | ADDR_MCONFIGPTR,
        is_cntr_addr or is_ext_addr when others;

    o_rdata          <= old_value;
    o_mtvec          <= mtvec_reg((XLEN - 1) downto 2) & BYTE_OFFSET_0;
    o_mtvec_vectored <= mtvec_mode;
    o_mepc           <= mepc_reg;

    -- Cálculo do valor modificado conforme os bits [1:0] de i_op (escrita, set ou clear de bits).
    with i_op(1 downto 0) select new_value <=
        i_wdata when CSR_OP_WRITE,
        old_value or i_wdata when CSR_OP_SET,
        old_value and (not i_wdata) when others;

    -- Uma escrita no banco do Zihpm só pode ler o próprio banco, então o valor antigo dela sai de bank_rdata: o
    -- caminho do minstret (vai-um, retirada pendente e seleção de leitura) não chega aos contadores de eventos.
    with i_op(1 downto 0) select hpm_wdata <=
        i_wdata when CSR_OP_WRITE,
        bank_rdata or i_wdata when CSR_OP_SET,
        bank_rdata and (not i_wdata) when others;

    has_write_effect <= '1' when (i_op(1 downto 0) = CSR_OP_WRITE or i_src_zero = '0') else '0';
    is_read_only     <= '1' when i_addr(11 downto 10) = CSR_ADDR_READ_ONLY else '0';
    o_illegal        <= (not known_use) or (has_write_effect and is_read_only);

    csr_write_valid <= '1' when (i_commit = '1' and has_write_effect = '1' and known_use = '1' and
                                    is_read_only = '0') else
                       '0';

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
    mepc_nxt <= trap_pc_q((XLEN - 1) downto 2) & BYTE_OFFSET_0 when trap_q = '1' else
                new_value((XLEN - 1) downto 2) & BYTE_OFFSET_0;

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
    o_irq_take    <= mstatus_mie when any_pend = '1' else '0';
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

    -- Contadores da extensão Zicntr.
    -- O banco seleciona o contador, cedo; aqui só se exclui a escrita em endereço somente-leitura.
    hpm_we <= cntr_gate and has_write_effect and (not is_read_only);

    mcycle_inc     <= not inhibit_reg(0);
    -- Os endereços dos contadores de máquina são sempre conhecidos e de leitura e escrita, então a escrita não precisa
    -- do decodificador geral: a seleção sai só do endereço e do efeito de escrita (registrados, cedo) e a porta de
    -- efetivação (pipe_run e traps, tardia) entra na última camada, com fanout de quatro.
    cntr_gate      <= i_commit and (not i_trap_early) and (not i_mret_take);
    mcycle_we_lo   <= cntr_gate and has_write_effect and to_sl(i_addr = ADDR_MCYCLE);
    mcycle_we_hi   <= cntr_gate and has_write_effect and to_sl(i_addr = ADDR_MCYCLEH);
    minstret_we_lo <= cntr_gate and has_write_effect and to_sl(i_addr = ADDR_MINSTRET);
    minstret_we_hi <= cntr_gate and has_write_effect and to_sl(i_addr = ADDR_MINSTRETH);

    gen_zicntr : if ISA_ZICNTR generate

        is_cntr_addr <= '1' when (i_addr = ADDR_MCYCLE or i_addr = ADDR_MCYCLEH or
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

    end generate gen_zicntr;

    gen_no_zicntr : if not ISA_ZICNTR generate
        is_cntr_addr <= '0';
        cntr_value   <= (others => '0');
        mcycle_lo    <= (others => '0');
        mcycle_hi    <= (others => '0');
        minstret_lo  <= (others => '0');
        minstret_hi  <= (others => '0');
        time_lo      <= (others => '0');
        time_hi      <= (others => '0');
        time_tick    <= '0';
    end generate gen_no_zicntr;

    -- Decodificação dos endereços de mcountinhibit e do Zihpm: a faixa pelos bits altos, o índice pelos 5 bits baixos.
    addr_range      <= i_addr(11 downto 5);
    addr_idx        <= i_addr(4 downto 0);
    idx_is_hpm      <= '1' when unsigned(addr_idx) >= HPM_FIRST_INDEX else '0';
    in_event_range  <= '1' when addr_range = RANGE_MHPMEVENT else '0';
    in_eventh_range <= '1' when addr_range = RANGE_MHPMEVENTH else '0';
    in_lo_range     <= '1' when (addr_range = RANGE_MHPMCOUNTER or addr_range = RANGE_HPMCOUNTER) else '0';
    in_hi_range     <= '1' when (addr_range = RANGE_MHPMCOUNTERH or addr_range = RANGE_HPMCOUNTERH) else '0';
    is_inhibit_addr <= in_event_range and to_sl(unsigned(addr_idx) = 0);

    -- Bits de mcountinhibit de mcycle e minstret.

    gen_inhibit : if ISA_ZICNTR generate
        inhibit_we  <= cntr_gate and has_write_effect and is_inhibit_addr;
        inhibit_nxt <= new_value(2 downto 0) and inhibit_mask;

        inst_inhibit_reg : entity work.generic_register
            generic map (
                data_width => inhibit_reg'length
            )
            port map (
                i_clk    => i_clk,
                i_rst    => i_rst,
                i_enable => inhibit_we,
                i_d      => inhibit_nxt,
                o_d      => inhibit_reg
            );

    end generate gen_inhibit;

    gen_no_inhibit : if not ISA_ZICNTR generate
        inhibit_we  <= '0';
        inhibit_nxt <= (others => '0');
        inhibit_reg <= (others => '0');
    end generate gen_no_inhibit;

    -- Banco de contadores de eventos da extensão Zihpm.

    gen_zihpm : if ISA_ZIHPM generate

        inst_hpm_bank : entity work.hpm_counter_bank
            generic map (
                hpm_counters    => hpm_counters,
                hpm_width       => hpm_width,
                registered_read => hpm_registered_read,
                registered_events => hpm_registered_events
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
                i_we          => hpm_we,
                i_wdata       => hpm_wdata,
                o_rdata       => bank_rdata,
                o_ovf_irq     => ovf_irq
            );

        is_ext_addr <= is_inhibit_addr or
                       (idx_is_hpm and (in_event_range or in_lo_range or in_hi_range or
                                           (to_sl(ISA_SSCOFPMF) and in_eventh_range)));
        bank_read_req <= is_ext_addr when hpm_registered_read else '0';
    end generate gen_zihpm;

    gen_no_zihpm : if not ISA_ZIHPM generate
        ovf_irq     <= '0';
        bank_rdata  <= (others => '0');
        bank_read_req <= '0';
        is_ext_addr <= is_inhibit_addr and to_sl(ISA_ZICNTR);
    end generate gen_no_zihpm;

    -- Leitura de mcountinhibit: os bits 2 a 0 daqui e os de 3 em diante do banco.
    inhibit_word(2 downto 0)  <= inhibit_reg and (2 downto 0 => is_inhibit_addr);
    inhibit_word((XLEN - 1) downto 3) <= (others => '0');
    -- O registrador de saída do banco guarda o valor do endereço anterior; só vale quando o endereço atual é do banco.
    ext_value                 <= (bank_rdata and (word_st'range => is_ext_addr)) or inhibit_word;

    -- Instâncias estruturais de flip_flop e generic_register para os CSRs.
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
