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
--   - O misa anuncia RV32I (RV32E quando RVE = true) e, quando ISA_M = true, a extensão M.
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
--   - Com ISA_U o banco do modo U (csr_umode_bank) guarda o modo de privilégio, MPP, MPRV, TW e mcounteren, e
--     o acesso de um modo abaixo do que o endereço pede, ou a um contador que mcounteren não libera, é ilegal. Com
--     PRIV_PMP_ENTRIES maior que zero o csr_pmp_bank guarda pmpcfg e pmpaddr, e com ISA_SMRNMI o csr_rnmi_bank guarda
--     os CSRs da Smrnmi: a interrupção não mascarável (i_nmi_take) e o MNRET (i_mnret_take) não tocam em mstatus, e
--     com mnstatus.NMIE em '0' nenhuma interrupção é tomada.
--   - O registrador mcountinhibit (0x320) existe com ISA_ZICNTR ou ISA_ZIHPM: o bit 0
--     inibe mcycle, o bit 2 inibe minstret e os bits de 3 a 2 + hpm_counters inibem os
--     contadores de eventos; os demais bits leem zero e ignoram a escrita (o time não
--     é inibível). Um contador inibido mantém o valor e continua legível e gravável.
--
-- Este bloco é o mestre: cada extensão traz o seu banco de CSRs na própria pasta
-- (csr_mmode_bank e csr_inhibit_bank em Zicsr, csr_counter_bank em Zicntr,
-- csr_hpm_bank em Zihpm, csr_jvt_bank em Zcmt, csr_umode_bank em U, csr_pmp_bank em
-- Smpmp, csr_rnmi_bank em Smrnmi e csr_debug_bank em Sdext), e aqui ficam a operação CSR, a
-- ilegalidade, a leitura registrada e a junção das leituras. Nenhum endereço responde em dois bancos.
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
use work.decode_pkg.all;
use work.pmp_consts.all;
use work.sdext_pkg.all;
use work.sdtrig_pkg.all;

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
        o_mtvec_vectored : out   std_logic;
        -- Pulso de tomada de uma interrupção não mascarável (Smrnmi); i_trap_pc é o PC da instrução abortada.
        i_nmi_take       : in    std_logic                                         := '0';
        -- Pulso que comanda o retorno de uma interrupção não mascarável (MNRET).
        i_mnret_take     : in    std_logic                                         := '0';
        -- O modo corrente é M (sempre '1' sem ISA_U).
        o_priv_m         : out   std_logic;
        -- O modo que loads e stores usam é M (MPRV).
        o_data_priv_m    : out   std_logic;
        -- mstatus.TW.
        o_tw             : out   std_logic;
        -- mnstatus.NMIE (sempre '1' sem ISA_SMRNMI).
        o_nmie           : out   std_logic;
        -- Endereço de retorno de uma interrupção não mascarável (mnepc).
        o_mnepc          : out   word_st;
        -- Campos pmpcfg das entradas de PMP.
        o_pmp_cfg        : out   pmp_cfg_array_t;
        -- pmpaddr das entradas de PMP.
        o_pmp_paddr      : out   pmp_word_array_t;
        -- Máscaras NAPOT das entradas de PMP.
        o_pmp_napot      : out   pmp_word_array_t;
        -- Alguma entrada de PMP ligada está travada, ou mseccfg restringe o modo M: o modo M também é conferido.
        o_pmp_locked     : out   std_logic;
        -- MML e MMWP de mseccfg (Smepmp).
        o_pmp_secfg      : out   pmp_secfg_st;
        -- Base da tabela de saltos (jvt com o modo em zero), zero sem ISA_ZCMT.
        o_jvt            : out   word_st;
        -- Controle do modo de depuração (Sdext).
        i_dbg            : in    dbg_ctrl_t                                         := DBG_CTRL_NONE;
        -- Pulso de entrada no modo de depuração; i_trap_pc é o endereço gravado em dpc.
        i_dbg_enter      : in    std_logic                                          := '0';
        -- Causa (dcsr.cause) dessa entrada.
        i_dbg_cause      : in    std_logic_vector(DBG_CAUSE_BITS - 1 downto 0)      := DBG_CAUSE_NONE;
        -- Há interrupção não mascarável pendente (dcsr.nmip).
        i_dbg_nmip       : in    std_logic                                          := '0';
        -- Endereço de retomada do modo de depuração.
        o_dpc            : out   word_st;
        -- dcsr.step.
        o_dbg_step       : out   std_logic;
        -- dcsr.ebreakm.
        o_dbg_ebreakm    : out   std_logic;
        -- dcsr.ebreaku.
        o_dbg_ebreaku    : out   std_logic;
        -- Uma instrução terminou neste ciclo, por retirada ou por exceção (icount).
        i_trig_step      : in    std_logic                                          := '0';
        -- O disparo pendente dos gatilhos foi tomado.
        i_trig_pend_taken : in   std_logic                                          := '0';
        -- Configuração dos gatilhos mcontrol6 (Sdtrig).
        o_trig_cfg       : out   trig_cfg_array_t;
        -- Há disparo pendente de icount, itrigger ou etrigger.
        o_trig_pending   : out   std_logic;
        -- O disparo pendente entra no modo de depuração.
        o_trig_pend_debug : out  std_logic;
        -- tcontrol.mte.
        o_trig_mte       : out   std_logic;
        -- Pulso de escrita do CSR que espelha data0.
        o_dbg_data_we    : out   std_logic;
        -- Valor escrito no CSR que espelha data0.
        o_dbg_data       : out   word_st
    );
end entity csr_file;

architecture rtl of csr_file is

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
    -- Escrita de instrução CSR no banco do Zihpm: sem trap nem mret no ciclo e em endereço de leitura e escrita.
    signal hpm_we         : std_logic;
    -- Porta tardia de efetivação das escritas nos contadores: instrução válida em EX, sem trap nem mret no ciclo.
    signal cntr_gate      : std_logic;
    -- Pedido de interrupção de estouro que o banco de contadores de eventos gera ('0' sem Sscofpmf).
    signal ovf_irq         : std_logic;
    -- Valor registrado dos bits 2 a 0 de mcountinhibit (só os bits do mask podem valer '1').
    signal inhibit_reg     : std_logic_vector(2 downto 0);
    -- Valor lido do CSR da extensão Zihpm ou de mcountinhibit selecionado por i_addr (zero nos outros).
    signal ext_value       : word_st;
    -- Efetiva a escrita nos contadores e em mcountinhibit: instrução com efeito de escrita, válida e sem trap nem mret.
    signal cntr_we          : std_logic;
    -- Endereços reconhecidos por cada banco: bit 0 modo máquina, 1 contadores, 2 mcountinhibit, 3 Zihpm, 4 modo U,
    -- 5 PMP, 6 Smrnmi, 7 jvt, 8 depuração e 9 gatilhos.
    signal bank_claims      : std_logic_vector(9 downto 0);
    -- Valor lido do banco dos gatilhos.
    signal trigger_value    : word_st;
    -- Valor lido do banco de depuração.
    signal debug_value      : word_st;
    -- dcsr.prv é M.
    signal dbg_prv_m        : std_logic;
    -- Controle de depuração, ausente sem ISA_SDEXT.
    signal dbg              : dbg_ctrl_t;
    -- Entrada no modo de depuração, '0' sem ISA_SDEXT.
    signal dbg_enter        : std_logic;
    -- Valor lido do banco do modo U.
    signal umode_value      : word_st;
    -- Valor lido do banco da PMP.
    signal pmp_value        : word_st;
    -- Valor lido do banco da Smrnmi.
    signal rnmi_value       : word_st;
    -- O modo corrente é M.
    signal priv_m           : std_logic;
    -- mnstatus.NMIE.
    signal nmie             : std_logic;
    -- O MNPP de mnstatus é M.
    signal mnpp_m           : std_logic;
    -- Campos de mstatus do banco do modo U.
    signal mstatus_u        : word_st;
    -- O acesso ao CSR é negado ao modo corrente.
    signal denied           : std_logic;
    -- A negação como a ilegalidade e a escrita a usam: registrada com registered_rdata.
    signal denied_use       : std_logic;
    -- denied capturado na borda anterior (registered_rdata).
    signal denied_q         : std_logic := '0';
    -- Valor lido do banco do modo máquina.
    signal mmode_value      : word_st;
    -- Valor lido do banco dos contadores.
    signal cntr_value       : word_st;
    -- O endereço é o de mcountinhibit.
    signal inhibit_known    : std_logic;
    -- Bits 2 a 0 de mcountinhibit como o programa os lê.
    signal inhibit_word     : word_st;
    -- Valor lido do banco do Zihpm.
    signal hpm_value        : word_st;
    -- Valor lido do banco do jvt (Zcmt).
    signal jvt_value        : word_st;

begin

    -- Sem ISA_SDEXT as entradas de depuração não são lidas.
    dbg       <= i_dbg when ISA_SDEXT else DBG_CTRL_NONE;
    dbg_enter <= i_dbg_enter when ISA_SDEXT else '0';

    direct_value <= mmode_value or cntr_value or umode_value or pmp_value or rnmi_value or jvt_value or debug_value or trigger_value;

    gen_rdata_comb : if not registered_rdata generate
        old_value  <= direct_value or ext_value;
        known_use  <= is_known_addr;
        denied_use <= denied;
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
                known_q  <= is_known_addr;
                denied_q <= denied;
            end if;

        end process proc_known_reg;

        known_use  <= known_q;
        denied_use <= denied_q;

    end generate gen_rdata_reg;

    o_bank_read <= '1' when registered_rdata else bank_read_req;

    is_known_addr <= '1' when bank_claims /= "0000000000" else '0';

    o_rdata <= old_value;

    -- Cálculo do valor modificado conforme os bits [1:0] de i_op (escrita, set ou clear de bits).
    with i_op(1 downto 0) select new_value <=
        i_wdata when CSR_OP_WRITE,
        old_value or i_wdata when CSR_OP_SET,
        old_value and (not i_wdata) when others;

    has_write_effect <= '1' when (i_op(1 downto 0) = CSR_OP_WRITE or i_src_zero = '0') else '0';
    is_read_only     <= '1' when i_addr(11 downto 10) = CSR_ADDR_READ_ONLY else '0';
    o_illegal        <= (not known_use) or denied_use or (has_write_effect and is_read_only);

    -- A interrupção não mascarável e a entrada no modo de depuração abortam a instrução sem passar por mstatus, então
    -- barram a escrita aqui.
    csr_write_valid <= '1' when (i_commit = '1' and has_write_effect = '1' and known_use = '1' and
                                    is_read_only = '0' and denied_use = '0' and i_nmi_take = '0' and
                                    dbg_enter = '0') else
                       '0';

    -- O banco do Zihpm seleciona o contador cedo; aqui só se exclui a escrita em endereço somente-leitura.
    hpm_we    <= cntr_gate and has_write_effect and (not is_read_only);
    cntr_gate <= i_commit and (not i_trap_early) and (not i_mret_take);
    cntr_we   <= cntr_gate and has_write_effect;

    -- A leitura dos bancos do Zihpm e do mcountinhibit entra depois do registrador de leitura.
    ext_value <= hpm_value or inhibit_word;

    -- Um endereço reconhecido por dois bancos é erro de mapa de CSRs.
    proc_claims_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            assert i_rst /= '0' or at_most_one(bank_claims)
                report "csr_file: o endereco responde em mais de um banco de CSRs"
                severity failure;
        end if;

    end process proc_claims_proc;

    inst_mmode_bank : entity work.csr_mmode_bank
        port map (
            i_clk            => i_clk,
            i_rst            => i_rst,
            i_addr           => i_addr,
            i_wdata          => new_value,
            i_we             => csr_write_valid,
            i_trap_take      => i_trap_take,
            i_trap_early     => i_trap_early,
            i_trap_cause     => i_trap_cause,
            i_trap_pc        => i_trap_pc,
            i_trap_tval      => i_trap_tval,
            i_mret_take      => i_mret_take,
            i_irq_software   => i_irq_software,
            i_irq_timer      => i_irq_timer,
            i_irq_external   => i_irq_external,
            i_ovf_irq        => ovf_irq,
            i_mstatus_u      => mstatus_u,
            i_user           => not priv_m,
            i_irq_block      => not nmie,
            o_known          => bank_claims(0),
            o_rdata          => mmode_value,
            o_mtvec          => o_mtvec,
            o_mtvec_vectored => o_mtvec_vectored,
            o_mepc           => o_mepc,
            o_irq_pending    => o_irq_pending,
            o_irq_take       => o_irq_take,
            o_irq_cause      => o_irq_cause
        );

    gen_zicntr : if ISA_ZICNTR generate

        inst_counter_bank : entity work.csr_counter_bank
            generic map (
                tick_cycles   => tick_cycles,
                time_external => time_external
            )
            port map (
                i_clk           => i_clk,
                i_rst           => i_rst,
                i_addr          => i_addr,
                i_wdata         => new_value,
                i_we            => cntr_we,
                i_inhibit       => inhibit_reg,
                i_retire        => i_retire,
                i_retire_cancel => i_retire_cancel,
                i_retire_hold   => i_retire_hold,
                i_mtime         => i_mtime,
                o_known         => bank_claims(1),
                o_rdata         => cntr_value
            );

    else generate
        bank_claims(1) <= '0';
        cntr_value     <= (others => '0');
    end generate gen_zicntr;

    gen_mcountinhibit : if ISA_ZICNTR or ISA_ZIHPM generate

        inst_inhibit_bank : entity work.csr_inhibit_bank
            port map (
                i_clk     => i_clk,
                i_rst     => i_rst,
                i_addr    => i_addr,
                i_wdata   => new_value,
                i_we      => cntr_we,
                o_known   => inhibit_known,
                o_inhibit => inhibit_reg,
                o_rdata   => inhibit_word
            );

    else generate
        inhibit_known <= '0';
        inhibit_reg   <= (others => '0');
        inhibit_word  <= (others => '0');
    end generate gen_mcountinhibit;

    bank_claims(2) <= inhibit_known;

    gen_zihpm : if ISA_ZIHPM generate

        inst_hpm_csr_bank : entity work.csr_hpm_bank
            generic map (
                hpm_counters      => hpm_counters,
                hpm_width         => hpm_width,
                registered_read   => hpm_registered_read,
                registered_events => hpm_registered_events
            )
            port map (
                i_clk         => i_clk,
                i_rst         => i_rst,
                i_addr        => i_addr,
                i_op          => i_op,
                i_wdata       => i_wdata,
                i_we          => hpm_we,
                i_priv_m      => priv_m,
                i_sel_inhibit => inhibit_known,
                i_events      => i_events,
                o_known       => bank_claims(3),
                o_rdata       => hpm_value,
                o_bank_read   => bank_read_req,
                o_ovf_irq     => ovf_irq
            );

    else generate
        bank_claims(3) <= '0';
        hpm_value      <= (others => '0');
        bank_read_req  <= '0';
        ovf_irq        <= '0';
    end generate gen_zihpm;

    gen_zcmt : if ISA_ZCMT generate

        inst_jvt_bank : entity work.csr_jvt_bank
            port map (
                i_clk   => i_clk,
                i_rst   => i_rst,
                i_addr  => i_addr,
                i_wdata => new_value,
                i_we    => csr_write_valid and (not i_trap_early) and (not i_mret_take),
                o_known => bank_claims(7),
                o_rdata => jvt_value,
                o_jvt   => o_jvt
            );

    else generate
        bank_claims(7) <= '0';
        jvt_value      <= (others => '0');
        o_jvt          <= (others => '0');
    end generate gen_zcmt;

    inst_umode_bank : entity work.csr_umode_bank
        generic map (
            hpm_counters => hpm_counters
        )
        port map (
            i_clk         => i_clk,
            i_rst         => i_rst,
            i_addr        => i_addr,
            i_wdata       => new_value,
            i_we          => csr_write_valid and (not i_trap_early) and (not i_mret_take),
            i_trap_take   => i_trap_take,
            i_mret_take   => i_mret_take,
            i_nmi_take    => i_nmi_take,
            i_mnret_take  => i_mnret_take,
            i_mnpp_m      => mnpp_m,
            i_nmie        => nmie,
            i_dbg_enter   => dbg_enter,
            i_dbg_resume  => dbg.resume,
            i_dbg_prv_m   => dbg_prv_m,
            o_known       => bank_claims(4),
            o_rdata       => umode_value,
            o_priv_m      => priv_m,
            o_data_priv_m => o_data_priv_m,
            o_tw          => o_tw,
            o_mstatus     => mstatus_u,
            o_denied      => denied
        );

    inst_pmp_bank : entity work.csr_pmp_bank
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_addr   => i_addr,
            i_wdata  => new_value,
            i_we     => csr_write_valid and (not i_trap_early) and (not i_mret_take),
            o_known  => bank_claims(5),
            o_rdata  => pmp_value,
            o_cfg    => o_pmp_cfg,
            o_paddr  => o_pmp_paddr,
            o_napot  => o_pmp_napot,
            o_locked => o_pmp_locked,
            o_secfg  => o_pmp_secfg
        );

    inst_rnmi_bank : entity work.csr_rnmi_bank
        port map (
            i_clk        => i_clk,
            i_rst        => i_rst,
            i_addr       => i_addr,
            i_wdata      => new_value,
            i_we         => csr_write_valid and (not i_trap_early) and (not i_mret_take),
            i_nmi_take   => i_nmi_take,
            i_pc         => i_trap_pc,
            i_mnret_take => i_mnret_take,
            i_priv_m     => priv_m,
            o_known      => bank_claims(6),
            o_rdata      => rnmi_value,
            o_nmie       => nmie,
            o_mnpp_m     => mnpp_m,
            o_mnepc      => o_mnepc
        );

    inst_debug_bank : entity work.csr_debug_bank
        port map (
            i_clk     => i_clk,
            i_rst     => i_rst,
            i_addr    => i_addr,
            i_wdata   => new_value,
            i_we      => csr_write_valid and (not i_trap_early) and (not i_mret_take),
            i_mode    => dbg.mode,
            i_enter   => dbg_enter,
            i_cause   => i_dbg_cause,
            i_pc      => i_trap_pc,
            i_priv_m  => priv_m,
            i_nmip    => i_dbg_nmip,
            i_data    => dbg.data,
            o_known   => bank_claims(8),
            o_rdata   => debug_value,
            o_dpc     => o_dpc,
            o_step    => o_dbg_step,
            o_ebreakm => o_dbg_ebreakm,
            o_ebreaku => o_dbg_ebreaku,
            o_prv_m   => dbg_prv_m,
            o_data_we => o_dbg_data_we,
            o_data    => o_dbg_data
        );

    gen_sdtrig : if ISA_SDTRIG generate

        inst_trigger_bank : entity work.csr_trigger_bank
            port map (
                i_clk        => i_clk,
                i_rst        => i_rst,
                i_addr       => i_addr,
                i_wdata      => new_value,
                i_we         => csr_write_valid and (not i_trap_early) and (not i_mret_take),
                i_mode       => dbg.mode,
                i_priv_m     => priv_m,
                i_trap_take  => i_trap_take,
                i_trap_cause => i_trap_cause,
                i_mret_take  => i_mret_take,
                i_step_done  => i_trig_step,
                i_pend_taken => i_trig_pend_taken,
                o_known      => bank_claims(9),
                o_rdata      => trigger_value,
                o_cfg        => o_trig_cfg,
                o_pending    => o_trig_pending,
                o_pend_debug => o_trig_pend_debug,
                o_mte        => o_trig_mte
            );

    else generate
        bank_claims(9)    <= '0';
        trigger_value     <= (others => '0');
        o_trig_cfg        <= (others => TRIG_CFG_OFF);
        o_trig_pending    <= '0';
        o_trig_pend_debug <= '0';
        o_trig_mte        <= '0';
    end generate gen_sdtrig;

    o_priv_m <= priv_m;
    o_nmie   <= nmie;

end architecture rtl;
