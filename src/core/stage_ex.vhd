-- =============================================================================
-- Estágio EX (Execute) do Pipeline RV32
--
-- Conecta estruturalmente as unidades funcionais de execução, adiantamento de
-- dados (forwarding), cálculo de desvios, gerenciador de escritas em memória e
-- unidades de extensão do estágio EX:
--   1. Unidade de adiantamento (forwarding_unit) e muxes de operandos rs1/rs2.
--   2. ULA principal (alu) e somadores de endereço-alvo de branch/JAL e JALR.
--   3. Unidade de multiplicação e divisão inteira (multdiv, quando ISA_M = true; só a multiplicação quando
--      ISA_ZMMUL = true).
--   4. Banco de CSRs e detector de exceções (csr_file e trap_unit, quando ISA_ZICSR = true).
--   5. Unidade de sincronização FENCE.I (fencei_unit, quando ISA_ZIFENCEI = true).
--   6. Unidade de condicionais zero (zicond_unit, quando ISA_ZICOND = true).
--   7. Unidades de manipulação de bits (bitmanip_ex: Zba, Zbb, Zbs, Zbkb, Zbc, Zbkc e Zbkx).
--   8. Gerenciador de alinhamento de escrita em memória (store_manager).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.alu_consts.all;
use work.fwd_consts.all;
use work.byte_mask_consts.all;
use work.decode_pkg.all;
use ieee.numeric_std.all;
use work.mem_map_consts.all;
use work.pmp_consts.all;
use work.trap_consts.all;
use work.sdext_pkg.all;
use work.sdtrig_pkg.all;

entity stage_ex is
    generic (
        -- Ciclos de clock do core por tick do contador time.
        tick_cycles   : positive              := 50;
        -- Quantidade de contadores de eventos reais da extensão Zihpm (índices 3 a 2 + hpm_counters).
        hpm_counters  : natural range 0 to 29 := 29;
        -- Largura em bits de cada contador de eventos real.
        hpm_width     : natural range 0 to 64 := 64;
        -- O CSR time espelha o mtime da plataforma (porta i_mtime) no lugar do contador próprio.
        time_external : boolean               := false;
        -- Endereço do tratador de uma interrupção não mascarável (Smrnmi).
        nmi_vector     : word_st              := (others => '0');
        -- Endereço do tratador das exceções tomadas com mnstatus.NMIE em '0' (Smrnmi).
        nmi_exc_vector : word_st              := (others => '0')
    );
    port (
        -- Vetor de eventos do SoC: o bit K vale '1' nos ciclos do evento de código K (contadores do Zihpm).
        i_hpm_events      : in    std_logic_vector(15 downto 0) := (others => '0');
        -- Interrupção de software de máquina (MSIP), de nível.
        i_irq_software    : in    std_logic                     := '0';
        -- Valor de 64 bits do mtime da plataforma, que o CSR time espelha com time_external.
        i_mtime           : in    std_logic_vector(63 downto 0) := (others => '0');
        -- Interrupção de timer de máquina (MTIP), de nível.
        i_irq_timer       : in    std_logic                     := '0';
        -- Interrupção externa de máquina (MEIP), de nível.
        i_irq_external    : in    std_logic                     := '0';
        -- Interrupção não mascarável (Smrnmi), de nível, no domínio de clock do núcleo.
        i_nmi             : in    std_logic                     := '0';
        -- A PMP negou a busca da instrução em EX.
        i_fetch_denied    : in    std_logic_vector(1 downto 0)  := "00";
        -- Sinal de clock principal do processador.
        i_clk             : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst             : in    std_logic;
        -- Indica que os estágios EX e MEM estão livres de stalls de memória/multdiv.
        i_base_run        : in    std_logic;
        -- Indica que os estágios anteriores a MEM estão avançando neste ciclo.
        i_pipe_run        : in    std_logic;
        -- Bit de validade da instrução no estágio EX.
        i_valid           : in    std_logic;
        -- Pulso de um ciclo: uma instrução foi retirada em EX (incrementa minstret).
        i_retire          : in    std_logic                     := '0';
        -- Endereço PC da instrução no estágio EX.
        i_pc              : in    word_st;
        -- Endereço da instrução seguinte à do estágio EX: PC + 4, ou PC + 2 numa instrução de 16 bits.
        i_pc4             : in    word_st;
        -- Índice do registrador fonte rs1 no estágio EX.
        i_rs1_idx         : in    reg_field_st;
        -- Índice do registrador destino rd no estágio EX.
        i_rd_idx          : in    reg_field_st;
        -- Valor original de rs1 vindo do registrador ID/EX.
        i_rs1_val         : in    word_st;
        -- Valor original de rs2 vindo do registrador ID/EX.
        i_rs2_val         : in    word_st;
        -- Imediato estendido de 32 bits vindo do registrador ID/EX.
        i_imm             : in    word_st;
        -- Seletor entre resultado de execução ('0') e PC + 4 ('1').
        i_sel_pc4_alu     : in    std_logic;
        -- Seletor entre rs2 ('0') e imediato ('1') para o operando B da ULA.
        i_sel_rs2_imm     : in    std_logic;
        -- Seletor entre PC ('0') e rs1 ('1') para o operando A da ULA.
        i_sel_pc_rs1      : in    std_logic;
        -- Código de operação da ULA.
        i_alu_op          : in    alu_op_st;
        -- Seleção one-hot do resultado da ULA vinda do registrador ID/EX.
        i_alu_sel         : in    alu_sel_st;
        -- Unidade que executa a instrução em EX, um bit por unidade (decodificado no ID).
        i_unit            : in    unit_st;
        -- A instrução em EX é uma micro-operação do Zcmp: nenhuma interrupção é tomada nela.
        i_seq_atomic      : in    std_logic                     := '0';
        -- A busca da entrada da tabela do Zcmt falhou: o rs1 da instrução é o endereço da entrada (causa 1).
        i_tbl_fault       : in    std_logic                     := '0';
        -- Classes SYSTEM decodificadas em ID (ECALL, EBREAK, MRET, WFI, SYSTEM ilegal).
        i_sysf            : in    std_logic_vector(6 downto 0) := (others => '0');
        -- Indica instrução inexistente em EX ('1' = ilegal; só gera exceção com ISA_ZICSR).
        i_illegal         : in    std_logic;
        -- Campo opcode da instrução no estágio EX.
        i_opcode          : in    opcode_st;
        -- Campo funct3 da instrução no estágio EX.
        i_funct3          : in    funct3_st;
        -- Cópias do seletor do adiantamento de rs1, resolvido no estágio ID e registrado em ID/EX.
        i_fwd_rs1         : in    fwd_sel_bus_st;
        -- Cópias do seletor do adiantamento de rs2, resolvido no estágio ID e registrado em ID/EX.
        i_fwd_rs2         : in    fwd_sel_bus_st;
        -- Valor calculado no estágio EX/MEM para adiantamento (forwarding).
        i_exmem_alu_out   : in    word_st;
        -- Resultado do estágio EX da instrução em MEM/WB (registrado), para adiantamento. Um load nunca é adiantado
        -- daqui.
        i_memwb_alu_out   : in    word_st;
        -- Dado final do estágio WB já registrado (WB2), para adiantamento (forwarding).
        i_wb2_data        : in    word_st;
        -- Confirmação de término do flush da cache de dados write-back (Zifencei).
        i_dc_done         : in    std_logic;
        -- Validade da instrução em EX antes do descarte pela exceção de MEM (FENCE.I sem cache de dados, espera de CSR
        -- e de desvio desalinhado, gatilho e trace).
        i_valid_raw       : in    std_logic;
        -- Exceção de endereço do acesso à memória do estágio MEM: tem prioridade sobre a deste estágio.
        i_mem_trap_take   : in    std_logic                     := '0';
        -- Código mcause da exceção do estágio MEM.
        i_mem_trap_cause  : in    word_st                        := (others => '0');
        -- PC da instrução em MEM que gerou a exceção (vira o mepc).
        i_mem_trap_pc     : in    word_st                        := (others => '0');
        -- Valor de mtval da exceção do estágio MEM.
        i_mem_trap_tval   : in    word_st                        := (others => '0');
        -- Resultado da ULA antes da seleção do resultado final (o endereço efetivo de um load ou store).
        o_alu_result      : out   word_st;
        -- Endereço efetivo de um load ou store, a soma direta do somador da ULA (sem a seleção do resultado).
        o_ea              : out   word_st;
        -- Resultado final de 32 bits do estágio EX (enviado ao registrador EX/MEM).
        o_final_result    : out   word_st;
        -- Valor de rs1 depois do adiantamento, o operando que a instrução em EX usa (para o registro de trace).
        o_fwd_rs1_val     : out   word_st;
        -- Valor de rs2 depois do adiantamento, o operando que a instrução em EX usa (para o registro de trace).
        o_fwd_rs2_val     : out   word_st;
        -- Dado alinhado para escrita em memória (enviado ao registrador EX/MEM).
        o_store_data      : out   word_st;
        -- Máscara de habilitação de bytes para escrita em memória (enviada ao EX/MEM).
        o_store_byte_mask : out   byte_mask_st;
        -- Indica desvio condicional tomado ou salto JAL no estágio EX.
        o_branch_taken    : out   std_logic;
        -- Indica salto indireto JALR tomado no estágio EX.
        o_jalr_taken      : out   std_logic;
        -- Endereço alvo calculado para desvio condicional ou JAL.
        o_branch_target   : out   word_st;
        -- Endereço alvo calculado e alinhado para salto JALR.
        o_jalr_target     : out   word_st;
        -- Endereço de redirecionamento prioritário (mepc, PC + 4 pós-FENCE.I ou mtvec).
        o_redirect_pc     : out   word_st;
        -- Pulso que indica tomada de exceção síncrona no estágio EX.
        o_trap_take       : out   std_logic;
        -- O trap tomado neste ciclo é uma interrupção, e a instrução em EX não gerou exceção (para o trace).
        o_trap_irq        : out   std_logic;
        -- Causa da exceção ou da interrupção tomada neste ciclo, no formato do mcause (para o trace).
        o_exc_cause       : out   word_st;
        -- Valor da exceção tomada neste ciclo, no formato do mtval (para o trace).
        o_exc_tval        : out   word_st;
        -- Pulso que sinaliza uma exceção detectada em EX sem Zicsr (o core não tem CSRs para registrá-la).
        o_trap_sig        : out   std_logic;
        -- Código de causa da exceção sinalizada, no formato do mcause (zero com Zicsr).
        o_trap_sig_cause  : out   word_st;
        -- PC da instrução que gerou a exceção sinalizada (zero com Zicsr).
        o_trap_sig_pc     : out   word_st;
        -- Pulso que indica execução de retorno de exceção (MRET) no estágio EX.
        o_mret_take       : out   std_logic;
        -- Pulso de invalidação da cache de instruções: a conclusão de FENCE.I sem o descarte por exceção de MEM.
        o_fencei_inval    : out   std_logic;
        -- Pulso de requisição de flush enviado à cache de dados write-back.
        o_dc_flush        : out   std_logic;
        -- Unidades que param o pipeline inteiro neste ciclo (o bit da ULA é o desvio que espera um ciclo).
        o_unit_hold       : out   unit_st;
        -- Unidades que seguram a instrução em EX enquanto MEM esvazia.
        o_unit_drain      : out   unit_st;
        -- Unidades cuja instrução descarta as que vêm atrás e reinicia a busca em o_redirect_pc.
        o_unit_flush      : out   unit_st;
        -- Pulso de 1 ciclo no término de uma operação M fundida com a anterior (evento 9 do Zihpm).
        o_muldiv_fused    : out   std_logic;
        -- O modo corrente é M.
        o_priv_m          : out   std_logic;
        -- O modo que loads e stores usam é M (MPRV).
        o_data_priv_m     : out   std_logic;
        -- Campos pmpcfg das entradas de PMP.
        o_pmp_cfg         : out   pmp_cfg_array_t;
        -- pmpaddr das entradas de PMP.
        o_pmp_paddr       : out   pmp_word_array_t;
        -- Máscaras NAPOT das entradas de PMP.
        o_pmp_napot       : out   pmp_word_array_t;
        -- Alguma entrada de PMP ligada está travada (vale também no modo M).
        o_pmp_locked      : out   std_logic;
        -- MML e MMWP de mseccfg (Smepmp).
        o_pmp_secfg       : out   pmp_secfg_st;
        -- Base da tabela de saltos (jvt com o modo em zero), zero sem ISA_ZCMT.
        o_jvt             : out   word_st;
        -- Controle do modo de depuração (Sdext).
        i_dbg             : in    dbg_ctrl_t                    := DBG_CTRL_NONE;
        -- O que este estágio diz ao controle de depuração.
        o_dbg             : out   dbg_stat_t
    );
end entity stage_ex;

architecture rtl of stage_ex is

    -- Valor do operando rs1 após seleção de forwarding.
    signal ex_fwd_rs1_val     : word_st;
    -- Valor do operando rs2 após seleção de forwarding.
    signal ex_fwd_rs2_val     : word_st;
    -- Primeiro operando entregue à entrada i_a da ULA.
    signal ex_alu_op_a        : word_st;
    -- Segundo operando entregue à entrada i_b da ULA.
    signal ex_alu_op_b        : word_st;
    -- Resultado calculado pela ULA principal.
    signal ex_alu_result      : word_st;
    -- Soma direta do somador da ULA, o endereço efetivo de um load ou store.
    signal ex_sum             : word_st;
    -- Flag de condição de desvio calculada pela ULA principal.
    signal ex_alu_branch_flag : std_logic;
    -- Operandos do comparador de desvio, com o bit de sinal invertido nas comparações com sinal.
    signal br_cmp_a : std_logic_vector((XLEN - 1) downto 0);
    -- Segundo operando do comparador de desvio.
    signal br_cmp_b : std_logic_vector((XLEN - 1) downto 0);
    -- A comparação do desvio é com sinal (BLT e BGE).
    signal br_signed : std_logic;
    -- Menor-que dos operandos do desvio.
    signal br_lt : std_logic;
    -- Igualdade dos operandos do desvio.
    signal br_eq : std_logic;
    -- Condição do desvio selecionada pelo funct3 que a operação da ULA carrega.
    signal br_cond : std_logic;
    -- Desvio condicional com alvo desalinhado em EX: o PC é múltiplo de 4, então o bit 1 do alvo é o do imediato.
    signal br_misal : std_logic;
    -- Ciclo de espera desse desvio, em que a condição é registrada.
    signal cf_wait : std_logic;
    -- A espera já aconteceu: a condição registrada vale.
    signal cf_wait_q : std_logic := '0';
    -- Condição do desvio registrada na espera.
    signal br_cond_q : std_logic := '0';
    -- Transferência de controle tomada, como o detector de trap a vê: o comparador não chega a ele.
    signal cf_trap_taken : std_logic;
    -- Resultado de 32 bits produzido pela unidade multdiv.
    signal ex_muldiv_result   : word_st;

    -- Sinais internos da extensão Zicsr e Trap Unit.
    signal csr_commit       : std_logic;
    -- Pulso de exceção entregue ao banco de CSRs: a deste estágio ou a do estágio MEM.
    signal csr_trap_take    : std_logic;
    -- Causa da exceção entregue ao banco de CSRs.
    signal csr_trap_cause   : word_st;
    -- PC da instrução que gerou a exceção entregue ao banco de CSRs.
    signal csr_trap_pc      : word_st;
    -- A busca da instrução em EX veio de região executável.
    signal fetch_ok         : std_logic;
    -- A busca das palavras da própria instrução vale (sem a da tabela do Zcmt).
    signal own_fetch_ok     : std_logic;
    -- Endereço da parte dessa busca que falhou.
    signal own_fault_addr   : word_st;
    -- Endereço da parte da busca que falhou (mtval).
    signal fetch_fault_addr : word_st;
    -- Valor de mtval da exceção entregue ao banco de CSRs.
    signal csr_trap_tval    : word_st;
    -- Indica que o campo rs1/zimm da instrução CSR é igual a zero.
    signal csr_src_zero     : std_logic;
    -- Dado de 32 bits para escrita/modificação no CSR.
    signal csr_wdata        : word_st;
    -- Valor antigo lido do registrador CSR selecionado.
    signal csr_rdata        : word_st;
    -- O endereço da instrução CSR em EX é do banco do Zihpm (leitura registrada).
    signal csr_bank_read    : std_logic;
    -- Já houve o ciclo de parada da instrução CSR que está em EX.
    signal csr_wait_done    : std_logic := '0';
    -- Parada deste ciclo.
    signal csr_wait_now     : std_logic;
    -- Indica acesso ilegal a registrador CSR.
    signal csr_illegal      : std_logic;
    -- Pulso interno de tomada de trap síncrono.
    signal trap_take_int    : std_logic;
    -- Exceção de EX sem a de desvio ou salto desalinhado.
    signal trap_take_nocf   : std_logic;
    -- Exceção de EX ou de MEM sem a de desvio ou salto desalinhado, para o gate dos contadores.
    signal csr_trap_early   : std_logic;
    -- Exceção detectada sem Zicsr: sinalizada na saída, sem redirecionar o PC.
    signal sig_take         : std_logic;
    -- Causa da exceção sinalizada sem Zicsr.
    signal sig_cause        : word_st;
    -- Valor adicional da exceção sinalizada sem Zicsr (não exportado: o core sem CSRs não tem mtval).
    signal sig_tval         : word_st;
    -- Saída de MRET do detector sem Zicsr (descartada: sem modo M não há retorno de trap).
    signal sig_mret         : std_logic;
    -- Pulso interno de retorno de trap (MRET).
    signal mret_take_int    : std_logic;
    -- Código da causa da exceção síncrona.
    signal trap_cause       : word_st;
    -- Valor informativo da exceção síncrona (mtval).
    signal trap_tval        : word_st;
    -- Endereço do tratador de trap armazenado em mtvec.
    signal csr_mtvec        : word_st;
    -- Endereço de retorno de trap armazenado em mepc.
    signal csr_mepc         : word_st;
    -- Há interrupção a tomar (pendente, habilitada e com mstatus.MIE em '1'), vinda do banco de CSRs.
    signal irq_take_pending : std_logic;
    -- A interrupção a tomar, sem as micro-operações de uma instrução do Zcmp, que não são interrompidas no meio.
    signal irq_take_gated   : std_logic;
    -- Código de mcause da interrupção a tomar.
    signal irq_cause        : word_st;
    -- A tomada de trap deste estágio é a de uma interrupção.
    signal trap_is_irq      : std_logic;
    -- Modo vetorado de mtvec.
    signal csr_mtvec_vec    : std_logic;
    -- Destino de uma interrupção no modo vetorado: BASE com os bits 5 a 2 trocados pelo código da causa.
    signal irq_vector_pc    : word_st;
    -- O modo corrente é M.
    signal csr_priv_m       : std_logic;
    -- mstatus.TW.
    signal csr_tw           : std_logic;
    -- mnstatus.NMIE.
    signal csr_nmie         : std_logic;
    -- Endereço de retorno de MNRET.
    signal csr_mnepc        : word_st;
    -- Interrupção não mascarável pendente e não mascarada.
    signal nmi_pending      : std_logic;
    -- Tomada de interrupção não mascarável neste ciclo.
    signal nmi_take_int     : std_logic;
    -- Pulso interno de MNRET.
    signal mnret_take_int   : std_logic;
    -- A parada pendente aborta a instrução em EX.
    signal dbg_halt_take    : std_logic;
    -- O EBREAK em EX entra no modo de depuração.
    signal dbg_ebreak_take  : std_logic;
    -- O hart entra no modo de depuração neste ciclo.
    signal dbg_enter        : std_logic;
    -- Interrupção não mascarável pendente, para dcsr.nmip.
    signal dbg_nmip         : std_logic;
    -- Causa (dcsr.cause) dessa entrada.
    signal dbg_cause        : std_logic_vector(DBG_CAUSE_BITS - 1 downto 0);
    -- Controle de depuração, ausente sem ISA_SDEXT.
    signal dbg              : dbg_ctrl_t;
    -- Classes SYSTEM como a unidade de trap as vê, sem o FENCE.I que a parada aborta.
    signal dbg_sysf         : std_logic_vector(6 downto 0);
    -- Endereço de retomada.
    signal csr_dpc          : word_st;
    -- dcsr.ebreakm.
    signal dbg_ebreakm      : std_logic;
    -- dcsr.ebreaku.
    signal dbg_ebreaku      : std_logic;
    -- dcsr.step.
    signal dbg_step         : std_logic;
    -- Escrita no espelho de data0.
    signal dbg_data_we      : std_logic;
    -- Valor escrito no espelho de data0.
    signal dbg_data         : word_st;
    -- Indica que houve desvio ou salto tomado na instrução atual em EX.
    signal ex_cf_taken      : std_logic;
    -- Endereço alvo do desvio ou salto tomado em EX.
    signal ex_cf_target     : word_st;
    -- Bit 1 do alvo de JALR, calculado só dos dois bits baixos dos operandos (sem esperar a soma de 32 bits da ULA).
    signal jalr_target_bit1 : std_logic;
    -- Bit 1 do alvo do desvio ou salto tomado, disponível cedo.
    signal ex_cf_bit1       : std_logic;
    -- Bits de XLEN - 1 a 2 do alvo do desvio ou salto tomado.
    signal ex_cf_target_hi  : std_logic_vector((XLEN - 1) downto 2);

    -- Parada da unidade multdiv.
    signal muldiv_stall    : std_logic;
    -- Parada da instrução CSR que espera a leitura registrada.
    signal csr_hold        : std_logic;
    -- Parada do desvio que espera um ciclo pela condição registrada.
    signal cf_hold         : std_logic;
    -- Parada do load ou store que espera a comparação do endereço pelos gatilhos.
    signal trig_hold       : std_logic;
    -- Há uma instrução em EX que os gatilhos conferem.
    signal trig_valid      : std_logic;
    -- A instrução em EX é um load ou um store.
    signal trig_load, trig_store : std_logic;
    -- Configuração dos gatilhos mcontrol6.
    signal trig_cfg        : trig_cfg_array_t;
    -- Disparo pendente de icount, itrigger ou etrigger, a ação dele e tcontrol.mte.
    signal trig_pending, trig_pend_debug, trig_mte : std_logic;
    -- Disparos, a ação deles e o uso do disparo pendente.
    signal trig_exec, trig_data, trig_debug, trig_pend_fire : std_logic;
    -- mtval dos disparos.
    signal trig_exec_tval, trig_data_tval : word_st;
    -- A exceção tomada é a de um gatilho.
    signal trap_is_trig    : std_logic;
    -- Uma instrução terminou, por retirada ou exceção (icount).
    signal trig_step       : std_logic;
    -- O disparo pendente é tomado neste ciclo.
    signal trig_pend_taken : std_logic;
    -- Um gatilho com essa ação entra no modo de depuração.
    signal dbg_trig_take   : std_logic;
    -- A unidade de FENCE.I aguarda o flush da cache de dados.
    signal fencei_busy     : std_logic;
    -- Pulso interno de conclusão de FENCE.I.
    signal fencei_take_int : std_logic;
    -- Conclusão de FENCE.I antes do descarte pela exceção de MEM.
    signal fencei_take_raw : std_logic;
    -- Validade da instrução em EX que a unidade de FENCE.I enxerga.
    signal fencei_valid    : std_logic;

    -- Resultado da instrução da extensão Zicond em EX.
    signal ex_zicond_result  : word_st;
    -- Resultado da unidade de manipulação de bits, zero fora dela.
    signal ex_bitm_result : word_st;
    -- A instrução de bits em EX espera o ciclo a mais.
    signal ex_bitm_wait   : std_logic;
    -- Retenção do pipeline pela espera, no bit da unidade da instrução.
    signal bitm_hold      : unit_st;
    -- A ULA fornece o resultado final.
    signal final_alu_en : std_logic;
    -- Resultado das demais fontes, zero quando é a ULA.
    signal final_other  : word_st;

    -- Sinais internos de cálculo de endereço e decisão de branch/JAL/JALR.
    signal branch_target_int : word_st;
    -- Decisão interna de desvio condicional ou JAL tomado.
    signal branch_taken_int  : std_logic;
    -- Decisão interna de salto JALR tomado.
    signal jalr_taken_int    : std_logic;

begin

    -- Sem ISA_SDEXT a entrada de depuração não é lida.
    dbg <= i_dbg when ISA_SDEXT else DBG_CTRL_NONE;

    -- =========================================================================
    -- Muxes de Operandos com Adiantamento
    -- =========================================================================
    -- Cada cópia do seletor registrado comanda uma fatia dos multiplexadores de operando.

    gen_fwd_slices : for i in 0 to FWD_COPIES - 1 generate
        -- Primeiro bit da fatia do operando.
        constant SLICE_LO : natural := (i * word_st'length) / FWD_COPIES;
        -- Último bit da fatia do operando.
        constant SLICE_HI : natural := (((i + 1) * word_st'length) / FWD_COPIES) - 1;
    begin

        inst_mux_fwd_rs1 : entity work.mux_4x1
            generic map (
                data_width => SLICE_HI - SLICE_LO + 1
            )
            port map (
                i_d0  => i_rs1_val(SLICE_HI downto SLICE_LO),
                i_d1  => i_memwb_alu_out(SLICE_HI downto SLICE_LO),
                i_d2  => i_exmem_alu_out(SLICE_HI downto SLICE_LO),
                i_d3  => i_wb2_data(SLICE_HI downto SLICE_LO),
                i_sel => i_fwd_rs1((2 * i) + 1 downto 2 * i),
                o_d   => ex_fwd_rs1_val(SLICE_HI downto SLICE_LO)
            );

        inst_mux_fwd_rs2 : entity work.mux_4x1
            generic map (
                data_width => SLICE_HI - SLICE_LO + 1
            )
            port map (
                i_d0  => i_rs2_val(SLICE_HI downto SLICE_LO),
                i_d1  => i_memwb_alu_out(SLICE_HI downto SLICE_LO),
                i_d2  => i_exmem_alu_out(SLICE_HI downto SLICE_LO),
                i_d3  => i_wb2_data(SLICE_HI downto SLICE_LO),
                i_sel => i_fwd_rs2((2 * i) + 1 downto 2 * i),
                o_d   => ex_fwd_rs2_val(SLICE_HI downto SLICE_LO)
            );

    end generate gen_fwd_slices;

    inst_mux_alu_a : entity work.mux_2x1
        generic map (
            data_width => word_st'length
        )
        port map (
            i_d0  => i_pc,
            i_d1  => ex_fwd_rs1_val,
            i_sel => i_sel_pc_rs1,
            o_d   => ex_alu_op_a
        );

    inst_mux_alu_b : entity work.mux_2x1
        generic map (
            data_width => word_st'length
        )
        port map (
            i_d0  => ex_fwd_rs2_val,
            i_d1  => i_imm,
            i_sel => i_sel_rs2_imm,
            o_d   => ex_alu_op_b
        );

    -- =========================================================================
    -- ULA Principal
    -- =========================================================================
    inst_alu : entity work.alu
        port map (
            i_op      => i_alu_op,
            i_res_sel => i_alu_sel,
            i_a       => ex_alu_op_a,
            i_b       => ex_alu_op_b,
            o_d       => ex_alu_result,
            o_sum     => ex_sum,
            o_branch  => ex_alu_branch_flag
        );

    -- =========================================================================
    -- Extensão M: Multiplicação e Divisão Inteira (multdiv)
    -- =========================================================================

    gen_m : if ISA_ZMMUL generate

        inst_muldiv : entity work.multdiv
            generic map (
                mul_impl   => MUL_IMPL,
                mul_radix  => MUL_RADIX,
                mul_stages => MUL_STAGES,
                div_radix  => DIV_RADIX
            )
            port map (
                i_clk       => i_clk,
                i_rst       => i_rst,
                i_valid     => i_valid,
                i_is_muldiv => i_unit(UNIT_MULDIV),
                i_funct3    => i_funct3,
                i_a         => ex_fwd_rs1_val,
                i_b         => ex_fwd_rs2_val,
                o_result    => ex_muldiv_result,
                o_stall     => muldiv_stall,
                o_busy      => open,
                o_done      => open,
                o_fused     => o_muldiv_fused
            );

    else generate
        muldiv_stall     <= '0';
        o_muldiv_fused   <= '0';
        ex_muldiv_result <= (others => '0');
    end generate gen_m;

    -- =========================================================================
    -- Extensão Zicond: Condicionais Zero (czero.eqz e czero.nez)
    -- =========================================================================

    gen_zicond : if ISA_ZICOND generate

        inst_zicond : entity work.zicond_unit
            port map (
                i_op     => i_alu_op,
                i_rs1    => ex_fwd_rs1_val,
                i_rs2    => ex_fwd_rs2_val,
                o_result => ex_zicond_result
            );

    else generate
        ex_zicond_result <= (others => '0');
    end generate gen_zicond;

    -- =========================================================================
    -- Manipulação de Bits: Zba, Zbb, Zbs, Zbkb, Zbc, Zbkc e Zbkx
    -- =========================================================================

    inst_bitmanip : entity work.bitmanip_ex
        port map (
            i_clk     => i_clk,
            i_rst     => i_rst,
            i_valid   => i_valid_raw,
            i_discard => i_mem_trap_take,
            i_run     => i_pipe_run,
            i_unit    => i_unit,
            i_op      => i_alu_op,
            i_opcode  => i_opcode,
            i_rs1     => ex_fwd_rs1_val,
            i_rs2     => ex_fwd_rs2_val,
            i_imm     => i_imm,
            o_result  => ex_bitm_result,
            o_wait    => ex_bitm_wait
        );

    -- A instrução de bits lenta retém o pipeline no ciclo da espera, na posição da unidade dela.
    bitm_hold <= i_unit and UNIT_BITMANIP and (unit_st'range => ex_bitm_wait);

    -- =========================================================================
    -- Extensão Zifencei: Sincronização de Memória de Instruções (FENCE.I)
    -- =========================================================================

    gen_fencei : if ISA_ZIFENCEI generate

        inst_fencei : entity work.fencei_unit
            port map (
                i_clk       => i_clk,
                i_rst       => i_rst,
                i_ex_valid  => fencei_valid,
                i_run       => i_base_run,
                i_opcode    => i_opcode,
                i_funct3    => i_funct3,
                i_dc_done   => i_dc_done,
                o_flush_req => o_dc_flush,
                o_busy      => fencei_busy,
                o_take      => fencei_take_raw
            );

    else generate
        fencei_take_raw <= '0';
        fencei_busy     <= '0';
        o_dc_flush      <= '0';
    end generate gen_fencei;

    -- Sem cache de dados a unidade de FENCE.I é puramente combinacional, então ela pode enxergar a instrução antes
    -- do descarte por uma exceção de MEM mais antiga. Com cache de dados ela guarda estado (flush pedido), e uma
    -- instrução descartada não pode armá-lo; por isso ali ela só enxerga a instrução válida de fato.
    -- Com uma parada que vale já nesta instrução (passo a passo ou reset), o FENCE.I não começa.
    fencei_valid <= '0' when dbg.halt_first = '1' else i_valid when MEM_L1D else i_valid_raw;

    -- Um FENCE.I descartado por uma exceção de MEM não redireciona o pipeline, mas ainda pode invalidar a cache de
    -- instruções: uma invalidação a mais só custa misses, e assim a invalidação não espera a conferência de
    -- endereço do estágio MEM, que vem de outro domínio de relógio.
    fencei_take_int <= fencei_take_raw and (not i_mem_trap_take);
    o_fencei_inval  <= fencei_take_raw;

    -- =========================================================================
    -- Extensão Zicsr e Detecção de Traps do Modo Máquina
    -- =========================================================================

    gen_csr : if ISA_ZICSR generate
        -- A exceção do estágio MEM é de uma instrução mais antiga: vale no lugar da deste estágio.
        -- A interrupção não mascarável não passa por mstatus nem mepc: chega ao banco por i_nmi_take.
        -- No modo de depuração nenhuma exceção é registrada, e a entrada nele não passa por mstatus nem mepc.
        csr_trap_take  <= ((trap_take_int and (not nmi_take_int)) or i_mem_trap_take) and
                          (not dbg.mode) and (not dbg_enter);
        csr_trap_early <= trap_take_nocf or i_mem_trap_take;
        csr_trap_cause <= i_mem_trap_cause when i_mem_trap_take = '1' else trap_cause;
        csr_trap_pc    <= i_mem_trap_pc when i_mem_trap_take = '1' else i_pc;
        csr_trap_tval  <= i_mem_trap_tval when i_mem_trap_take = '1' else trap_tval;

        csr_commit   <= i_unit(UNIT_CSR) and i_valid and i_pipe_run;
        -- A parada entra pelo caminho da interrupção, que já aborta a instrução em EX sem efeito algum; no modo de
        -- depuração e no passo a passo nenhuma interrupção é tomada.
        irq_take_gated <= (irq_take_pending and (not dbg.mode) and (not dbg.irq_block) and (not i_seq_atomic)) or
                          (dbg.halt and ((not i_seq_atomic) or dbg.halt_first));
        -- A classe FENCE.I, que a unidade de trap não aborta, sai quando a parada vale já nesta instrução.
        dbg_sysf       <= i_sysf(6) & (i_sysf(5) and (not dbg.halt_first)) & i_sysf(4 downto 0);

        dbg_halt_take   <= trap_take_int and trap_is_irq and dbg.halt;
        dbg_ebreak_take <= '1' when (ISA_SDEXT and trap_take_int = '1' and trap_is_irq = '0' and dbg.mode = '0' and
                                        trap_cause = CAUSE_BREAKPOINT and
                                        ((csr_priv_m and dbg_ebreakm) or
                                            ((not csr_priv_m) and dbg_ebreaku)) = '1') else
                           '0';
        dbg_trig_take   <= '1' when (ISA_SDEXT and ISA_SDTRIG and trap_take_int = '1' and trap_is_trig = '1' and
                                        trig_debug = '1' and i_mem_trap_take = '0') else
                           '0';
        dbg_enter       <= dbg_halt_take or dbg_ebreak_take or dbg_trig_take;
        dbg_nmip        <= i_nmi when ISA_SMRNMI else '0';
        dbg_cause       <= DBG_CAUSE_TRIGGER when dbg_trig_take = '1' else
                           DBG_CAUSE_EBREAK when dbg_ebreak_take = '1' else dbg.cause;
        trig_step       <= (i_retire or (trap_take_int and (not trap_is_irq)) or i_mem_trap_take) and
                           (not dbg.mode) and (not dbg_enter);
        trig_pend_taken <= trap_take_int and trap_is_trig and trig_pend_fire;
        csr_wait_now <= i_unit(UNIT_CSR) and i_valid_raw and csr_bank_read and (not csr_wait_done) and
                        (not i_mem_trap_take);
        -- Um desvio com alvo desalinhado, caso de exceção, gasta um ciclo a mais: o trap usa a condição registrada,
        -- e o comparador não alimenta o detector de trap nem o descarte do pipeline.
        -- Com ISA_ZCA todo alvo é múltiplo de 2 e não há alvo desalinhado.
        br_misal <= '1' when (not ISA_ZCA and i_valid_raw = '1' and i_opcode = OPCODE_BRANCH and i_imm(1) = '1') else
                    '0';
        cf_wait  <= br_misal and (not cf_wait_q);

        proc_cf_wait_proc : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                if i_rst = '1' then
                    cf_wait_q <= '0';
                else
                    cf_wait_q <= br_misal and (cf_wait or (cf_wait_q and (not i_pipe_run)));
                end if;
                if cf_wait = '1' then
                    br_cond_q <= br_cond and i_alu_op(ALU_BIT_CLASS) and i_alu_op(ALU_BIT_INV);
                end if;
            end if;

        end process proc_cf_wait_proc;

        cf_trap_taken <= (i_valid and br_cond_q and cf_wait_q) when i_opcode = OPCODE_BRANCH else
                         i_valid when (i_opcode = OPCODE_JAL or i_opcode = OPCODE_JALR) else
                         '0';

        csr_hold     <= csr_wait_now;
        cf_hold      <= cf_wait;

        proc_csr_wait_proc : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                if i_rst = '1' then
                    csr_wait_done <= '0';
                else
                    csr_wait_done <= csr_wait_now;
                end if;
            end if;

        end process proc_csr_wait_proc;

        csr_src_zero <= '1' when i_rs1_idx = REG_ZERO else '0';
        csr_wdata    <= ex_fwd_rs1_val when i_funct3(2) = '0' else
                        (XLEN - 1 downto 5 => '0') & i_rs1_idx;

        inst_csr_file : entity work.csr_file
            generic map (
                tick_cycles         => tick_cycles,
                hpm_counters        => hpm_counters,
                hpm_width           => hpm_width,
                time_external       => time_external,
                registered_rdata    => true,
                hpm_registered_read => true,
                hpm_registered_events => true
            )
            port map (
                i_clk            => i_clk,
                i_rst            => i_rst,
                i_commit         => csr_commit,
                i_addr           => i_imm(11 downto 0),
                i_op             => i_funct3,
                i_wdata          => csr_wdata,
                i_src_zero       => csr_src_zero,
                o_rdata          => csr_rdata,
                o_bank_read      => csr_bank_read,
                o_illegal        => csr_illegal,
                i_trap_take      => csr_trap_take,
                i_trap_early     => csr_trap_early,
                i_trap_cause     => csr_trap_cause,
                i_trap_pc        => csr_trap_pc,
                i_trap_tval      => csr_trap_tval,
                i_mret_take      => mret_take_int,
                i_retire         => i_retire,
                i_retire_cancel  => i_mem_trap_take,
                i_retire_hold    => not i_base_run,
                i_events         => i_hpm_events,
                o_mtvec          => csr_mtvec,
                o_mepc           => csr_mepc,
                i_mtime          => i_mtime,
                i_irq_software   => i_irq_software,
                i_irq_timer      => i_irq_timer,
                i_irq_external   => i_irq_external,
                o_irq_pending    => open,
                o_irq_take       => irq_take_pending,
                o_irq_cause      => irq_cause,
                o_mtvec_vectored => csr_mtvec_vec,
                i_nmi_take       => nmi_take_int,
                i_mnret_take     => mnret_take_int,
                i_dbg            => dbg,
                i_dbg_enter      => dbg_enter,
                i_dbg_cause      => dbg_cause,
                i_dbg_nmip       => dbg_nmip,
                o_dpc            => csr_dpc,
                o_dbg_step       => dbg_step,
                o_dbg_ebreakm    => dbg_ebreakm,
                o_dbg_ebreaku    => dbg_ebreaku,
                o_dbg_data_we    => dbg_data_we,
                o_dbg_data       => dbg_data,
                i_trig_step      => trig_step,
                i_trig_pend_taken => trig_pend_taken,
                o_trig_cfg       => trig_cfg,
                o_trig_pending   => trig_pending,
                o_trig_pend_debug => trig_pend_debug,
                o_trig_mte       => trig_mte,
                o_priv_m         => csr_priv_m,
                o_data_priv_m    => o_data_priv_m,
                o_tw             => csr_tw,
                o_nmie           => csr_nmie,
                o_mnepc          => csr_mnepc,
                o_pmp_cfg        => o_pmp_cfg,
                o_pmp_paddr      => o_pmp_paddr,
                o_pmp_napot      => o_pmp_napot,
                o_pmp_locked     => o_pmp_locked,
                o_pmp_secfg      => o_pmp_secfg,
                o_jvt            => o_jvt
            );

        -- O alvo desalinhado depende só do bit 1 do alvo, porque o bit 0 é zero: no JALR ele sai da soma dos dois
        -- bits baixos de rs1 e do imediato, e no desvio e no JAL, do somador de PC mais imediato. O alvo completo
        -- (a soma da ULA) só alimenta mtval, então a causa 0 não espera a ULA.
        jalr_target_bit1 <= ex_alu_op_a(1) xor ex_alu_op_b(1) xor (ex_alu_op_a(0) and ex_alu_op_b(0));
        ex_cf_bit1       <= jalr_target_bit1 when jalr_taken_int = '1' else branch_target_int(1);
        ex_cf_target_hi  <= ex_sum((XLEN - 1) downto 2) when jalr_taken_int = '1' else
                          branch_target_int((XLEN - 1) downto 2);

        ex_cf_taken  <= cf_trap_taken;
        ex_cf_target <= ex_cf_target_hi & ex_cf_bit1 & '0';

        sig_take  <= '0';
        sig_cause <= (others => '0');
        sig_tval  <= (others => '0');
        sig_mret  <= '0';

        -- A busca vale se o PC da instrução cai na BOOT_MEMORY, na memória de instruções ou na de dados no barramento;
        -- sai de um registrador, fora do caminho da ULA.
        -- A instrução de 32 bits em endereço múltiplo de 2 e não de 4 (Zca) ocupa a palavra do PC e a seguinte: a busca
        -- vale se as duas são executáveis e nenhuma foi negada pela PMP, que chega conferida do estágio ID; mtval
        -- recebe o endereço da parte que falhou.
        inst_fetch_access : entity work.fetch_access
            port map (
                i_pc         => i_pc,
                i_pc4        => i_pc4,
                i_denied     => i_fetch_denied,
                o_ok         => own_fetch_ok,
                o_fault_addr => own_fault_addr
            );

        -- A entrada da tabela do Zcmt é parte da busca da instrução: a falha dela é a causa 1, com mtval no endereço
        -- da entrada, que o sequenciador põe em rs1. A falha das palavras da própria instrução vem antes.
        fetch_ok         <= own_fetch_ok and (not i_tbl_fault);
        fetch_fault_addr <= i_rs1_val when (i_tbl_fault = '1' and own_fetch_ok = '1') else own_fault_addr;

        -- As micro-operações de uma instrução do Zcmp não são interrompidas, nem pela NMI.
        nmi_pending <= i_nmi and csr_nmie and (not i_seq_atomic) and (not dbg.mode) and (not dbg.irq_block) and
                       (not dbg.halt) when ISA_SMRNMI else
                       '0';

        inst_trap_unit : entity work.trap_unit
            generic map (
                check_ea    => false,
                predecoded  => true
            )
            port map (
                i_fetch_ok    => fetch_ok or dbg.mode,
                i_pc          => fetch_fault_addr,
                i_ex_valid    => i_valid,
                i_run         => i_pipe_run,
                i_opcode      => i_opcode,
                i_funct3      => i_funct3,
                i_rd_idx      => i_rd_idx,
                i_rs1_idx     => i_rs1_idx,
                i_imm12       => i_imm(11 downto 0),
                i_sysf        => dbg_sysf,
                i_ea          => (others => '0'),
                i_cf_taken    => ex_cf_taken,
                i_cf_target   => ex_cf_target,
                i_csr_illegal => csr_illegal,
                i_illegal     => i_illegal,
                i_irq_take    => irq_take_gated,
                i_irq_cause   => irq_cause,
                i_priv_m      => csr_priv_m,
                i_tw          => csr_tw,
                i_nmi         => nmi_pending,
                o_mnret_take  => mnret_take_int,
                o_nmi         => nmi_take_int,
                o_take        => trap_take_int,
                o_take_nocf   => trap_take_nocf,
                o_mret_take   => mret_take_int,
                i_trig_exec      => trig_exec,
                i_trig_data      => trig_data,
                i_trig_exec_tval => trig_exec_tval,
                i_trig_data_tval => trig_data_tval,
                o_trig           => trap_is_trig,
                o_irq         => trap_is_irq,
                o_cause       => trap_cause,
                o_tval        => trap_tval
            );

        gen_sdtrig : if ISA_SDTRIG generate

            trig_valid <= i_valid_raw and (not i_mem_trap_take);
            trig_load  <= '1' when i_opcode = OPCODE_LOAD else '0';
            trig_store <= '1' when i_opcode = OPCODE_STORE else '0';

            inst_trigger_unit : entity work.trigger_unit
                port map (
                    i_clk        => i_clk,
                    i_rst        => i_rst,
                    i_cfg        => trig_cfg,
                    i_pending    => trig_pending,
                    i_pend_debug => trig_pend_debug,
                    i_mte        => trig_mte,
                    i_debug_mode => dbg.mode,
                    i_priv_m     => csr_priv_m,
                    i_valid      => trig_valid,
                    i_run        => i_pipe_run,
                    i_load       => trig_load,
                    i_store      => trig_store,
                    i_pc         => i_pc,
                    i_ea         => ex_sum,
                    o_wait       => trig_hold,
                    o_fire_exec  => trig_exec,
                    o_fire_data  => trig_data,
                    o_debug      => trig_debug,
                    o_pend_fire  => trig_pend_fire,
                    o_exec_tval  => trig_exec_tval,
                    o_data_tval  => trig_data_tval
                );

        else generate
            trig_hold      <= '0';
            trig_exec      <= '0';
            trig_data      <= '0';
            trig_debug     <= '0';
            trig_pend_fire <= '0';
            trig_exec_tval <= (others => '0');
            trig_data_tval <= (others => '0');
        end generate gen_sdtrig;

    else generate
        -- Sem CSRs o detector só sinaliza: qualquer instrução CSR é ilegal e um desvio desalinhado não é checado.
        inst_trap_detect : entity work.trap_unit
            generic map (
                check_ea    => true,
                predecoded  => true
            )
            port map (
                i_sysf        => i_sysf,
                i_ex_valid    => i_valid,
                i_run         => i_pipe_run,
                i_opcode      => i_opcode,
                i_funct3      => i_funct3,
                i_rd_idx      => i_rd_idx,
                i_rs1_idx     => i_rs1_idx,
                i_imm12       => i_imm(11 downto 0),
                i_ea          => ex_alu_result,
                i_cf_taken    => '0',
                i_cf_target   => (others => '0'),
                i_csr_illegal => '1',
                i_illegal     => i_illegal,
                o_take        => sig_take,
                o_mret_take   => sig_mret,
                o_trig        => open,
                o_irq         => open,
                o_cause       => sig_cause,
                o_tval        => sig_tval
            );

        trap_take_int    <= '0';
        mret_take_int    <= '0';
        mnret_take_int   <= '0';
        nmi_take_int     <= '0';
        nmi_pending      <= '0';
        csr_priv_m       <= '1';
        csr_tw           <= '0';
        csr_nmie         <= '1';
        csr_mnepc        <= (others => '0');
        o_data_priv_m    <= '1';
        o_pmp_cfg        <= (others => (others => '0'));
        o_pmp_paddr      <= (others => (others => '0'));
        o_pmp_napot      <= (others => (others => '0'));
        o_pmp_locked     <= '0';
        o_pmp_secfg      <= (others => '0');
        trap_is_irq      <= '0';
        csr_mtvec_vec    <= '0';
        irq_take_pending <= '0';
        irq_cause        <= (others => '0');
        trap_cause       <= (others => '0');
        trap_tval        <= (others => '0');
        csr_mtvec        <= (others => '0');
        csr_mepc         <= (others => '0');
        o_jvt            <= (others => '0');
        ex_cf_taken      <= '0';
        ex_cf_target     <= (others => '0');
        csr_commit       <= '0';
        csr_wait_now     <= '0';
        csr_hold         <= '0';
        cf_hold          <= '0';
        csr_src_zero     <= '0';
        csr_wdata        <= (others => '0');
        csr_rdata        <= (others => '0');
        csr_bank_read    <= '0';
        csr_illegal      <= '0';
        dbg_sysf         <= (others => '0');
        dbg_halt_take    <= '0';
        dbg_ebreak_take  <= '0';
        dbg_enter        <= '0';
        dbg_nmip         <= '0';
        dbg_cause        <= DBG_CAUSE_NONE;
        csr_dpc          <= (others => '0');
        dbg_ebreakm      <= '0';
        dbg_ebreaku      <= '0';
        dbg_step         <= '0';
        dbg_data_we      <= '0';
        dbg_data         <= (others => '0');
        trig_hold        <= '0';
        trap_is_trig     <= '0';
        dbg_trig_take    <= '0';
    end generate gen_csr;

    o_trap_take      <= trap_take_int;
    o_trap_irq       <= trap_is_irq;
    -- Sem Zicsr a causa e o valor são os do detector que só sinaliza.
    o_exc_cause      <= trap_cause when ISA_ZICSR else sig_cause;
    o_exc_tval       <= trap_tval when ISA_ZICSR else sig_tval;
    o_trap_sig       <= sig_take;
    o_trap_sig_cause <= sig_cause when sig_take = '1' else (others => '0');
    o_trap_sig_pc    <= i_pc when sig_take = '1' else (others => '0');
    -- MNRET descarta o pipeline e reinicia a busca como o MRET.
    -- A saída do modo de depuração também reinicia a busca, em dpc.
    o_mret_take      <= mret_take_int or mnret_take_int or dbg.resume;
    o_dbg            <=
    (
        enter   => dbg_enter,
        exc     => dbg.mode and (trap_take_int or i_mem_trap_take),
        step    => dbg_step,
        data_we => dbg_data_we,
        data    => dbg_data
    );
    o_priv_m         <= csr_priv_m;

    -- Uma interrupção no modo vetorado vai a BASE + 4 x causa; a BASE tem 64 bytes de alinhamento nesse modo e a
    -- causa vale no máximo 13, então a soma é a troca dos bits 5 a 2 pelos 4 bits baixos do código da causa.
    irq_vector_pc <= csr_mtvec((XLEN - 1) downto 6) & trap_cause(3 downto 0) & BYTE_OFFSET_0;

    o_redirect_pc <= csr_dpc when dbg.resume = '1' else
                     csr_mepc when mret_take_int = '1' else
                     csr_mnepc when mnret_take_int = '1' else
                     i_pc4 when fencei_take_int = '1' else
                     nmi_vector when nmi_take_int = '1' else
                     nmi_exc_vector when (ISA_SMRNMI and csr_nmie = '0') else
                     irq_vector_pc when (trap_is_irq = '1' and csr_mtvec_vec = '1') else
                     csr_mtvec;

    -- =========================================================================
    -- Seleção do Resultado de Execução e Cálculo de Desvios / Store Manager
    -- =========================================================================

    -- O resultado da ULA é o último a chegar: entra num único E-OU final. As demais fontes, que partem de registradores
    -- ou ficam prontas antes, são reunidas em paralelo; a unidade da instrução escolhe uma só, e PC + 4 (JAL e JALR,
    -- que são do RV32I) vale sobre elas.
    final_alu_en <= '1' when (i_sel_pc4_alu = '0' and (i_unit and UNIT_WITH_RESULT) = UNIT_NONE) else '0';
    final_other  <= i_pc4 when i_sel_pc4_alu = '1' else
                    (ex_muldiv_result and (word_st'range => i_unit(UNIT_MULDIV))) or
                    (csr_rdata and (word_st'range => i_unit(UNIT_CSR))) or
                    (ex_zicond_result and (word_st'range => i_unit(UNIT_ZICOND))) or
                    ex_bitm_result;
    o_final_result <= final_other or (ex_alu_result and (word_st'range => final_alu_en));

    o_unit_hold  <= unit_st'(UNIT_ALU => cf_hold or trig_hold, UNIT_MULDIV => muldiv_stall, UNIT_CSR => csr_hold,
                             others => '0') or bitm_hold;
    o_unit_drain <= (UNIT_FENCEI => fencei_busy, others => '0');
    o_unit_flush <= (UNIT_FENCEI => fencei_take_int, others => '0');

    inst_branch_target_adder : entity work.adder
        generic map (
            data_width => word_st'length
        )
        port map (
            i_a => i_pc,
            i_b => i_imm,
            o_d => branch_target_int
        );

    -- Comparador próprio do desvio, direto dos operandos adiantados: a decisão não passa pelo somador-subtrator da ULA
    -- (seletores de operando e inversão de B), que é o caminho crítico até o PC.
    br_signed <= not i_alu_op(1);
    br_cmp_a  <= (ex_fwd_rs1_val(XLEN - 1) xor br_signed) & ex_fwd_rs1_val(XLEN - 2 downto 0);
    br_cmp_b  <= (ex_fwd_rs2_val(XLEN - 1) xor br_signed) & ex_fwd_rs2_val(XLEN - 2 downto 0);
    br_lt     <= '1' when unsigned(br_cmp_a) < unsigned(br_cmp_b) else '0';
    br_eq     <= '1' when ex_fwd_rs1_val = ex_fwd_rs2_val else '0';

    with i_alu_op(2 downto 0) select br_cond <=
        br_eq when FUNCT3_BEQ,
        not br_eq when FUNCT3_BNE,
        br_lt when FUNCT3_BLT | FUNCT3_BLTU,
        not br_lt when FUNCT3_BGE | FUNCT3_BGEU,
        '0' when others;

    -- Uma palavra ilegal (JALR com funct3 diferente de 0, JAL com rd acima de x15 no RV32E) não redireciona o PC,
    -- com Zicsr ou sem ele.
    branch_taken_int <= (i_valid and br_cond and i_alu_op(ALU_BIT_CLASS) and
                         i_alu_op(ALU_BIT_INV)) when i_opcode = OPCODE_BRANCH else
                        (i_valid and (not i_illegal)) when i_opcode = OPCODE_JAL else
                        '0';

    jalr_taken_int <= (i_valid and (not i_illegal)) when i_opcode = OPCODE_JALR else '0';

    o_branch_target <= branch_target_int;
    -- O alvo do JALR, (rs1 + imm) & ~1, sai direto do somador, sem a seleção do resultado da ULA.
    o_jalr_target   <= ex_sum((XLEN - 1) downto 1) & '0';
    o_alu_result    <= ex_alu_result;
    o_ea            <= ex_sum;
    o_fwd_rs1_val   <= ex_fwd_rs1_val;
    o_fwd_rs2_val   <= ex_fwd_rs2_val;
    o_branch_taken  <= branch_taken_int;
    o_jalr_taken    <= jalr_taken_int;

    inst_store_manager : entity work.store_manager
        port map (
            i_opcode      => i_opcode,
            i_funct3      => i_funct3,
            i_byte_offset => ex_sum(1 downto 0),
            i_rs2_data    => ex_fwd_rs2_val,
            o_data        => o_store_data,
            o_byte_mask   => o_store_byte_mask
        );

end architecture rtl;
