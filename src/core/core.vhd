-- =============================================================================
-- Topo Estrutural do Processador RISC-V RV32 em Pipeline de 5 Estágios (core)
--
-- Conecta estruturalmente os 5 estágios do pipeline e seus 4 registradores de
-- barreira temporal:
--   stage_if -> reg_if_id -> stage_id -> reg_id_ex -> stage_ex ->
--   reg_ex_mem -> stage_mem -> reg_mem_wb -> stage_wb
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.utils_pkg.all;
use work.pipeline_types.all;
use work.decode_pkg.all;
use work.fwd_consts.all;
use work.mem_map_consts.all;
use work.trace_pkg.all;
use work.rhti_pkg.all;
use work.pmp_consts.all;
use work.csr_addr_consts.all;
use work.sdext_pkg.all;

entity core is
    generic (
        -- ---------------------------------------------------------------------------
        -- Seção implementação: como o núcleo é construído, sem mudar a ISA visível ao software. A ISA e o
        -- mapa de memória vêm do config_pkg.
        -- ---------------------------------------------------------------------------
        -- O CSR time espelha o mtime da plataforma (porta i_mtime, o CLINT) no lugar do contador próprio; sem CLINT
        -- fica falso.
        time_external : boolean                      := false;
        -- Ciclos de clock do core por tick do contador time (50 dá 1 MHz a 50 MHz).
        tick_cycles   : positive                     := 50;
        -- Quantidade de contadores de eventos reais da extensão Zihpm (índices 3 a 2 + hpm_counters); os outros leem
        -- zero.
        hpm_counters  : natural range 0 to 29        := 29;
        -- Largura em bits de cada contador de eventos real, de 0 a 64.
        hpm_width     : natural range 0 to 64        := 64;
        -- Endereço adiantado às memórias de instrução (o_if_addr_nx traz o PC do ciclo seguinte e a instrução do alvo
        -- de um desvio chega um ciclo depois): as memórias de instrução têm o mesmo clock do núcleo.
        early_fetch_addr : boolean                   := false;
        -- Liga o registro de instruções retiradas (RVFI) na porta o_trace, usado na verificação; desligado, a porta
        -- fica em TRACE_NONE. Os sinais para o codificador de trace (o_rhti) dependem só de DBG_TRACE.
        rvfi_trace    : boolean                      := false;
        -- Endereço do tratador de uma interrupção não mascarável (ISA_SMRNMI), alinhado a 4 bytes.
        nmi_vector     : word_st := std_logic_vector(to_unsigned(4, XLEN));
        -- Endereço do tratador das exceções tomadas com mnstatus.NMIE em '0' (ISA_SMRNMI), alinhado a 4 bytes.
        nmi_exc_vector : word_st := std_logic_vector(to_unsigned(8, XLEN))
    );
    port (
        -- Sinal de clock principal do processador.
        i_clk : in    std_logic;
        -- Sinal de reset ativo em '1': assíncrono nos registradores de uso geral, síncrono nos de pipeline.
        i_rst : in    std_logic;

        -- Endereço de busca de instrução (PC atual no estágio IF).
        o_if_addr          : out   addr_st;
        -- Endereço que as memórias de instrução leem na borda deste ciclo (o PC do ciclo seguinte, com
        -- early_fetch_addr).
        o_if_addr_nx       : out   addr_st;
        -- Habilitação de leitura da memória de instruções no estágio IF.
        o_if_rden          : out   std_logic;
        -- Palavra de instrução retornada pela BOOT_MEMORY.
        i_boot_memory_data : in    word_st;
        -- Palavra de instrução retornada pela memória de instruções (porta 1).
        i_imem_data        : in    word_st;

        -- Endereço de leitura de dados na segunda porta da memória de instruções (estágio MEM).
        o_imem_addr2 : out   addr_st;
        -- Habilitação de leitura de dados na segunda porta da memória de instruções (estágio MEM).
        o_imem_rden2 : out   std_logic;
        -- Palavra de dados lida da segunda porta da memória de instruções (recebida no estágio WB).
        i_imem_data2 : in    word_st;

        -- Endereço de acesso à memória de dados interna (estágio MEM).
        o_dmem_addr    : out   addr_st;
        -- Palavra de dados alinhada para escrita na memória de dados interna (estágio MEM).
        o_dmem_wdata   : out   word_st;
        -- Palavra de dados lida da memória de dados interna (recebida no estágio WB).
        i_dmem_rdata   : in    word_st;
        -- Habilitação geral da memória de dados interna (estágio MEM).
        o_dmem_en      : out   std_logic;
        -- Habilitação de escrita na memória de dados interna (estágio MEM).
        o_dmem_wren    : out   std_logic;
        -- Habilitação de leitura na memória de dados interna (estágio MEM).
        o_dmem_rden    : out   std_logic;
        -- Máscara de habilitação de escrita por byte na memória de dados interna (estágio MEM).
        o_dmem_byteena : out   byte_mask_st;

        -- Endereço de acesso à porta externa de dados (estágio MEM): as memórias de instruções e de dados no barramento
        -- e todo endereço fora da BOOT_MEMORY e dessas duas memórias.
        o_ext_addr    : out   addr_st;
        -- Palavra de dados alinhada para escrita na porta externa (estágio MEM).
        o_ext_wdata   : out   word_st;
        -- Máscara de habilitação de bytes na porta externa (estágio MEM).
        o_ext_byteena : out   byte_mask_st;
        -- Habilitação de leitura na porta externa (estágio MEM).
        o_ext_rden    : out   std_logic;
        -- Habilitação de escrita na porta externa (estágio MEM).
        o_ext_wren    : out   std_logic;
        -- O acesso de MEM cai numa memória do barramento com ready próprio (a de instruções ou a de dados no
        -- barramento), decidido em EX e registrado no EX/MEM; o interconector o usa no lugar de decodificar o endereço
        -- (vale com o acesso).
        o_ext_is_mem  : out   std_logic;
        -- Endereço efetivo do acesso que está no estágio EX (a saída do somador da ULA), que chega a MEM no próximo
        -- avanço do pipeline. Uma cache atrás da porta externa pode ler as suas RAMs com ele um ciclo antes do acesso.
        o_ex_ea       : out   addr_st;
        -- O acesso em MEM cruza o limite de uma palavra e usa dois endereços de memória; só o primeiro é o de EX, então
        -- uma cache que leu adiantado com o_ex_ea não pode usar essa leitura para ele.
        o_ext_cross   : out   std_logic;
        -- O acesso em MEM é um store (o bit do EX/MEM, sem o bloqueio do trap): uma cache decide o ready com ele, sem
        -- esperar a decisão do trap, que bloqueia só o pedido de escrita.
        o_ext_store   : out   std_logic;
        -- Palavra de dados lida da porta externa.
        i_ext_rdata   : in    word_st    := (others => '0');
        -- Sinaliza que o escravo externo concluiu a transação atual.
        i_ext_ready   : in    std_logic := '1';
        -- Sinaliza, junto de i_ext_ready, que a transação atual terminou em erro porque nenhum escravo atende o
        -- endereço; o estágio MEM gera a falha de acesso de load ou store (causas 5 e 7) com o endereço em mtval.
        i_ext_error   : in    std_logic := '0';
        -- Indica ao escravo externo que o estágio MEM avançou neste ciclo.
        o_mem_advance : out   std_logic;

        -- Palavra de instrução fornecida pela cache de instruções externa (região atendida pelo barramento).
        i_ic_data  : in    word_st    := (others => '0');
        -- Indica que a cache de instruções externa possui a instrução válida para o PC atual.
        i_ic_ready : in    std_logic := '1';
        -- Indica que o endereço de busca atual (o_if_addr) é atendido pelo barramento (cache de instruções).
        o_ic_sel   : out   std_logic;
        -- Pulso que comanda a invalidação da cache de instruções externa (instrução FENCE.I).
        o_ic_inval : out   std_logic;

        -- Pulso que requisita o flush da cache de dados write-back (instrução FENCE.I).
        o_dc_flush : out   std_logic;
        -- Pulso de confirmação de término do flush da cache de dados write-back.
        i_dc_done  : in    std_logic := '0';

        -- Pulso de um ciclo: uma exceção ocorreu e o core não tem CSRs para registrá-la (só existe sem Zicsr; '0' com
        -- Zicsr).
        o_trap           : out   std_logic;
        -- Código de causa da exceção sinalizada, no formato do mcause (zero com Zicsr).
        o_trap_cause     : out   word_st;
        -- PC da instrução que gerou a exceção sinalizada (zero com Zicsr).
        o_trap_pc        : out   word_st;
        -- Pulso de um ciclo: o núcleo toma uma exceção síncrona, tratada em mtvec com Zicsr ou apenas sinalizada em
        -- o_trap sem ele.
        o_trap_take      : out   std_logic;
        -- Pulso de um ciclo: uma instrução foi retirada em EX (válida, com o pipeline andando e sem exceção).
        o_retire         : out   std_logic;
        -- Parada pedida pelo codificador de trace (o_stall dele): a instrução em ID espera, e as que já saíram dela
        -- terminam.
        i_trace_stall    : in    std_logic := '0';
        -- Registro da instrução retirada, no formato RVFI (trace_pkg): em TRACE_NONE (zero) com rvfi_trace em false.
        o_trace          : out   trace_t;
        -- Interface de instruções da RHTI para o codificador de trace: em RHTI_INSTR_NONE sem DBG_TRACE.
        o_rhti           : out   rhti_instr_t;
        -- Interface de dados da RHTI: em RHTI_DATA_NONE sem DBG_TRACE_DATA.
        o_rhti_data      : out   rhti_data_t;
        -- Eventos das caches e da memória de instruções para os contadores do Zihpm: bit 0 falha da cache de
        -- instruções (evento 5), bit 1 falha da cache de dados (6), bit 2 ciclo de espera pela memória de
        -- instruções (7); pulsos de um ciclo.
        i_hpm_ext_events : in    std_logic_vector(2 downto 0)  := (others => '0');
        -- Interrupção de software de máquina (MSIP), de nível, no domínio de clock do núcleo; fontes de outro domínio
        -- passam por um synchronizer.
        i_irq_software   : in    std_logic                     := '0';
        -- Valor de 64 bits do mtime da plataforma, que time e timeh espelham com time_external.
        i_mtime          : in    std_logic_vector(63 downto 0) := (others => '0');
        -- Interrupção de timer de máquina (MTIP), de nível, no domínio de clock do núcleo.
        i_irq_timer      : in    std_logic                     := '0';
        -- Interrupção externa de máquina (MEIP), de nível, no domínio de clock do núcleo.
        i_irq_external   : in    std_logic                     := '0';
        -- Interrupção não mascarável (Smrnmi), de nível, no domínio de clock do núcleo; sem ISA_SMRNMI é ignorada.
        i_nmi            : in    std_logic                     := '0';

        -- Interface do Debug Module (extensão Sdext), toda no domínio de clock do núcleo; sem ISA_SDEXT as entradas são
        -- ignoradas e as saídas ficam em '0'. O protocolo está no cabeçalho de debug_ctrl.
        -- Pedido de parada, de nível.
        i_dbg_haltreq      : in    std_logic := '0';
        -- Pedido de retomada, de nível.
        i_dbg_resumereq    : in    std_logic := '0';
        -- Pedido de parada logo depois do reset.
        i_dbg_resethaltreq : in    std_logic := '0';
        -- Reconhece o reset sinalizado em o_dbg_havereset.
        i_dbg_ackhavereset : in    std_logic := '0';
        -- O hart está parado no modo de depuração.
        o_dbg_halted       : out   std_logic;
        -- O hart está rodando.
        o_dbg_running      : out   std_logic;
        -- Pulso: o pedido de retomada foi atendido.
        o_dbg_resumeack    : out   std_logic;
        -- O hart passou por um reset ainda não reconhecido.
        o_dbg_havereset    : out   std_logic;
        -- O Debug Module oferece uma instrução ao hart parado.
        i_dbg_instr_valid  : in    std_logic := '0';
        -- A instrução oferecida.
        i_dbg_instr        : in    std_logic_vector(31 downto 0) := (others => '0');
        -- A instrução é aceita neste ciclo.
        o_dbg_instr_ready  : out   std_logic;
        -- Pulso: a instrução aceita terminou.
        o_dbg_instr_done   : out   std_logic;
        -- Com o_dbg_instr_done: a instrução terminou em exceção.
        o_dbg_instr_err    : out   std_logic;
        -- Valor de data0 do Debug Module, lido pelo CSR 0x7B4.
        i_dbg_data         : in    word_st := (others => '0');
        -- Valor que o hart escreve no CSR 0x7B4.
        o_dbg_data         : out   word_st;
        -- Pulso de escrita do CSR 0x7B4.
        o_dbg_data_we      : out   std_logic
    );
end entity core;

architecture rtl of core is

    -- =========================================================================
    -- Sinais globais de avanço, stall e flush entre estágios
    -- =========================================================================
    -- Indica que a unidade multdiv está ocupada no estágio EX (evento 1 do Zihpm).
    signal muldiv_stall   : std_logic;
    -- Pulso de término de uma operação M fundida com a anterior (evento 9 do Zihpm).
    signal muldiv_fused   : std_logic;
    -- Indica que a porta externa está em espera no estágio MEM.
    signal sdram_wait     : std_logic;
    -- Indica que os estágios EX e MEM estão livres de stalls de execução/memória.
    signal base_run       : std_logic;
    -- Stall global combinado para a unidade de detecção de hazards (HDU).
    signal pipe_stall     : std_logic;
    -- Habilitação de avanço para o registrador ID/EX e estágios anteriores a MEM.
    signal pipe_run       : std_logic;
    -- Vetor de eventos dos contadores do Zihpm, um bit por código de evento.
    signal hpm_events     : std_logic_vector(15 downto 0);
    -- Valor de mis_stall no ciclo anterior (para o pulso de início de um acesso desalinhado).
    signal mis_stall_q    : std_logic := '0';
    -- Ciclo de parada por dependência de load: a HDU parou o IF/ID sem que o pipeline estivesse parado por outro
    -- motivo.
    signal load_use_stall : std_logic;

    -- Sinal de flush síncrono do registrador IF/ID.
    signal flush_if_id     : std_logic;
    -- Sinal de flush síncrono do registrador ID/EX.
    signal flush_id_ex     : std_logic;
    -- Sinal de flush síncrono do registrador EX/MEM.
    signal flush_ex_mem    : std_logic;
    -- Pulso de exceção sinalizada sem Zicsr, que mata a instrução em EX sem redirecionar o PC.
    signal trap_sig        : std_logic;
    -- A memória avança neste ciclo: sem parada de multdiv nem espera da porta externa, mesmo com a etapa 1 de um acesso
    -- desalinhado.
    signal mem_run         : std_logic;
    -- O acesso em MEM cruza a palavra e é executado em duas etapas.
    signal mis_cross       : std_logic;
    -- Etapa 1 de um acesso desalinhado em andamento: o pipeline espera.
    signal mis_stall       : std_logic;
    -- Endereço da etapa corrente do acesso desalinhado.
    signal mis_addr        : word_st;
    -- Dado de escrita da etapa corrente do acesso desalinhado.
    signal mis_data        : word_st;
    -- Máscara de bytes da etapa corrente do acesso desalinhado.
    signal mis_mask        : byte_mask_st;
    -- Primeira palavra lida por um load desalinhado, retida para o estágio WB.
    signal mis_first_word  : word_st;
    -- Região de instruções do load em WB, decodificada na entrada do registrador MEM/WB.
    signal memwb_is_imem   : std_logic;
    -- Região da porta externa do load em WB, decodificada na entrada do registrador MEM/WB.
    signal memwb_is_sdram  : std_logic;
    -- Cruzamento de palavra do load em WB, decodificado na entrada do registrador MEM/WB.
    signal memwb_is_cross  : std_logic;
    -- O endereço do load em WB passa de ADDR_BITS.
    signal memwb_is_beyond : std_logic;
    -- Posição do dado do load em WB, decodificada na entrada do registrador MEM/WB.
    signal memwb_ext_off   : std_logic_vector(1 downto 0);
    -- Deslocamento do load que cruza em WB, um bit por byte, decodificado na entrada do registrador MEM/WB.
    signal memwb_cross_sel : std_logic_vector(2 downto 0);
    -- Endereço que o estágio MEM de fato apresenta às memórias.
    signal mem_addr        : word_st;
    -- Dado de escrita que o estágio MEM de fato apresenta às memórias.
    signal mem_wdata       : word_st;
    -- Máscara de bytes que o estágio MEM de fato apresenta às memórias.
    signal mem_mask        : byte_mask_st;

    -- =========================================================================
    -- Sinais do Estágio IF -> Registrador IF/ID
    -- =========================================================================
    -- Endereço PC atual gerado no estágio IF.
    signal if_pc          : word_st;
    -- Endereço PC + 4 gerado no estágio IF.
    signal if_pc4         : word_st;
    -- Instrução de 32 bits buscada no estágio IF.
    signal if_instr       : word_st;
    -- Validade da instrução buscada no estágio IF.
    signal if_instr_valid : std_logic;

    -- =========================================================================
    -- Modo de depuração (Sdext)
    -- =========================================================================
    -- Controle de depuração levado ao estágio EX.
    signal dbg_ctrl       : dbg_ctrl_t;
    -- O que o estágio EX diz ao controle de depuração.
    signal dbg_stat       : dbg_stat_t;
    -- Instrução de entrada de IF/ID: a buscada ou a do Debug Module.
    signal ifid_in_instr  : word_st;
    -- Validade da entrada de IF/ID.
    signal ifid_in_valid  : std_logic;
    -- Habilitação do PC: a da HDU, parada no modo de depuração.
    signal fetch_pc_we    : std_logic;
    -- O hart está no modo de depuração ou entra nele neste ciclo.
    signal dbg_hide       : std_logic;
    -- Exceção de EX vista pelo registro de trace, sem as do modo de depuração.
    signal trace_ex_trap  : std_logic;
    -- Desvio para um tratador visto pelo registro de trace.
    signal trace_enter    : std_logic;

    -- =========================================================================
    -- Sinais do Registrador IF/ID -> Estágio ID
    -- =========================================================================
    -- Bit de validade registrado em IF/ID.
    signal ifid_valid : std_logic;
    -- Endereço PC registrado em IF/ID.
    signal ifid_pc    : word_st;
    -- Endereço PC + 4 registrado em IF/ID.
    signal ifid_pc4   : word_st;
    -- Instrução registrada em IF/ID, como a memória a entregou (a de 16 bits nos bits [15:0]).
    signal ifid_instr : word_st;

    -- =========================================================================
    -- Sinais do Estágio ID -> Registrador ID/EX (e HDU)
    -- =========================================================================
    -- Habilitação de atualização do PC gerada pela HDU no estágio ID.
    signal id_pc_we       : std_logic;
    -- Habilitação de atualização do registrador IF/ID gerada pela HDU no estágio ID.
    signal ifid_write_en  : std_logic;
    -- Repetição da busca: a instrução de IF/ID veio sem resposta da I-cache.
    signal if_replay      : std_logic;
    -- Bit de validade de entrada do registrador ID/EX após filtragem de bolha.
    signal id_valid_out   : std_logic;
    -- Índice do registrador fonte rs1 decodificado no estágio ID.
    signal id_rs1_idx     : reg_field_st;
    -- Índice do registrador fonte rs2 decodificado no estágio ID.
    signal id_rs2_idx     : reg_field_st;
    -- Índice do registrador destino rd decodificado no estágio ID.
    signal id_rd_idx      : reg_field_st;
    -- Valor de 32 bits lido de rs1 no estágio ID.
    signal id_rs1_val     : word_st;
    -- Valor de 32 bits lido de rs2 no estágio ID.
    signal id_rs2_val     : word_st;
    -- Imediato estendido de 32 bits gerado no estágio ID.
    signal id_imm         : word_st;
    -- Seletor entre resultado de execução e PC + 4 gerado no estágio ID.
    signal id_sel_pc4_alu : std_logic;
    -- Seletor de fonte de Write-Back gerado no estágio ID.
    signal id_wb_sel      : wb_sel_st;
    -- Habilitação de escrita no banco de registradores gerada no estágio ID.
    signal id_we_reg      : std_logic;
    -- Modo de extensão de leitura da memória de dados gerado no estágio ID.
    signal id_ext_dmem_op  : ext_dmem_op_st;
    -- Seletor entre rs2 e imediato gerado no estágio ID.
    signal id_sel_rs2_imm : std_logic;
    -- Seletor entre PC e rs1 gerado no estágio ID.
    signal id_sel_pc_rs1  : std_logic;
    -- Código de operação da ULA gerado no estágio ID.
    signal id_alu_op      : alu_op_st;
    -- Seleção one-hot do resultado da ULA decodificada no estágio ID.
    signal id_alu_sel     : alu_sel_st;
    -- Seletor do adiantamento de rs1 resolvido no estágio ID.
    signal id_fwd_rs1     : fwd_sel_st;
    -- Seletor do adiantamento de rs2 resolvido no estágio ID.
    signal id_fwd_rs2     : fwd_sel_st;
    -- Unidade da instrução, decodificada em ID.
    signal id_unit        : unit_st;
    -- Indicador de instrução inexistente gerado no estágio ID.
    signal id_illegal     : std_logic;
    -- Habilitação de escrita na memória de dados gerada no estágio ID.
    signal id_we_dmem     : std_logic;
    -- Habilitação de leitura na memória de dados gerada no estágio ID.
    signal id_re_dmem     : std_logic;
    -- Habilitação geral da memória de dados gerada no estágio ID.
    signal id_en_dmem     : std_logic;
    -- Campo opcode extraído no estágio ID.
    signal id_opcode      : opcode_st;
    -- Campo funct3 extraído no estágio ID.
    signal id_funct3      : funct3_st;

    -- =========================================================================
    -- Sinais do Registrador ID/EX -> Estágio EX
    -- =========================================================================
    -- Bit de validade registrado em ID/EX.
    signal ex_valid       : std_logic;
    -- Endereço PC registrado em ID/EX.
    signal ex_pc          : word_st;
    -- Endereço PC + 4 registrado em ID/EX.
    signal ex_pc4         : word_st;
    -- Índice do registrador fonte rs1 registrado em ID/EX.
    signal ex_rs1_idx     : reg_field_st;
    -- Índice do registrador destino rd registrado em ID/EX.
    signal ex_rd_idx      : reg_field_st;
    -- Valor de rs1 registrado em ID/EX.
    signal ex_rs1_val     : word_st;
    -- Valor de rs2 registrado em ID/EX.
    signal ex_rs2_val     : word_st;
    -- Imediato estendido registrado em ID/EX.
    signal ex_imm         : word_st;
    -- Seletor entre execução e PC + 4 registrado em ID/EX.
    signal ex_sel_pc4_alu : std_logic;
    -- Seletor de fonte de Write-Back registrado em ID/EX.
    signal ex_wb_sel      : wb_sel_st;
    -- Habilitação de escrita em registrador registrada em ID/EX.
    signal ex_we_reg      : std_logic;
    -- Modo de extensão de leitura da memória registrado em ID/EX.
    signal ex_ext_dmem_op  : ext_dmem_op_st;
    -- Seletor rs2/imediato registrado em ID/EX.
    signal ex_sel_rs2_imm : std_logic;
    -- Seletor PC/rs1 registrado em ID/EX.
    signal ex_sel_pc_rs1  : std_logic;
    -- Código de operação da ULA registrado em ID/EX.
    signal ex_alu_op      : alu_op_st;
    -- Seleção one-hot do resultado da ULA registrada em ID/EX.
    signal ex_alu_sel     : alu_sel_st;
    -- Cópias do seletor do adiantamento de rs1 registradas em ID/EX.
    signal ex_fwd_rs1     : fwd_sel_bus_st;
    -- Cópias do seletor do adiantamento de rs2 registradas em ID/EX.
    signal ex_fwd_rs2     : fwd_sel_bus_st;
    -- Unidade da instrução registrada em ID/EX.
    signal ex_unit        : unit_st;
    -- Unidades de EX que param o pipeline inteiro.
    signal ex_unit_hold   : unit_st;
    -- Unidades de EX que seguram a instrução enquanto MEM esvazia.
    signal ex_unit_drain  : unit_st;
    -- Unidades de EX que descartam as instruções de trás.
    signal ex_unit_flush  : unit_st;
    -- Alguma unidade para o pipeline inteiro neste ciclo.
    signal unit_hold      : std_logic;
    -- Alguma unidade segura a instrução em EX enquanto MEM esvazia.
    signal unit_drain     : std_logic;
    -- Alguma unidade descarta as instruções de trás.
    signal unit_flush     : std_logic;
    -- Classes SYSTEM decodificadas em ID, em ID e em EX.
    signal id_sysf        : std_logic_vector(6 downto 0);
    -- Classes SYSTEM registradas em ID/EX.
    signal ex_sysf        : std_logic_vector(6 downto 0);
    -- Micro-operação do Zcmp (bit 1) e há mais depois dela (bit 0), em ID.
    signal id_seq         : std_logic_vector(1 downto 0);
    -- As mesmas marcas, registradas em ID/EX.
    signal ex_seq         : std_logic_vector(1 downto 0);
    -- Indicador de instrução inexistente registrado em ID/EX.
    signal ex_illegal     : std_logic;
    -- Habilitação de escrita na memória registrada em ID/EX.
    signal ex_we_dmem     : std_logic;
    -- Habilitação de leitura na memória registrada em ID/EX.
    signal ex_re_dmem     : std_logic;
    -- A instrução em EX é um load com rd diferente de x0, registrado em ID/EX.
    signal ex_ld          : std_logic;
    -- Habilitação geral da memória registrada em ID/EX.
    signal ex_en_dmem     : std_logic;
    -- Campo opcode registrado em ID/EX.
    signal ex_opcode      : opcode_st;
    -- Salto por tabela do Zcmt (bit 0) com a busca da entrada em falha (bit 1), em ID e registrado em ID/EX.
    signal id_tbl         : std_logic_vector(1 downto 0);
    -- As mesmas marcas do salto por tabela, registradas em ID/EX.
    signal ex_tbl         : std_logic_vector(1 downto 0);
    -- Valor de rs1 do registro de trace: o salto por tabela não lê registrador.
    signal trace_rs1      : word_st;
    -- Base da tabela de saltos do Zcmt (jvt).
    signal csr_jvt        : word_st;
    -- Há uma instrução CSR em EX, que pode escrever jvt.
    signal ex_is_csr      : std_logic;
    -- O sequenciador do Zcmt pede a leitura de uma entrada da tabela, no endereço tbl_addr.
    signal tbl_fetch      : std_logic;
    -- Endereço da entrada da tabela.
    signal tbl_addr       : word_st;
    -- Palavra da entrada lida pela porta de instruções.
    signal tbl_word       : word_st;
    -- A palavra da entrada vale neste ciclo.
    signal tbl_ready      : std_logic;
    -- A proteção de memória nega a busca da entrada (ligação da PMP).
    signal tbl_denied     : std_logic;
    -- A PMP permite essa busca.
    signal tbl_allowed    : std_logic;
    -- Habilitação do PC da HDU, sem as paradas dos sequenciadores.
    signal id_hdu_pc_we   : std_logic;
    -- Campo funct3 registrado em ID/EX.
    signal ex_funct3      : funct3_st;

    -- =========================================================================
    -- Sinais do Estágio EX -> Registrador EX/MEM e Realimentação de Controle para IF
    -- =========================================================================
    -- Resultado final de 32 bits produzido no estágio EX.
    signal ex_final_result   : word_st;
    -- Dado alinhado para escrita em memória produzido no estágio EX.
    signal ex_store_data     : word_st;
    -- Máscara de bytes para escrita em memória produzida no estágio EX.
    signal ex_store_byteena  : byte_mask_st;
    -- Valor de rs1 depois do adiantamento, na instrução em EX (alimenta o registro de trace).
    signal ex_trace_rs1      : word_st;
    -- Valor de rs2 depois do adiantamento, na instrução em EX (alimenta o registro de trace).
    signal ex_trace_rs2      : word_st;
    -- Endereço da instrução seguinte pelo fluxo de EX: o tratador de um trap, mepc num MRET, o alvo do desvio ou
    -- do salto tomado, ou pc + 4.
    signal ex_pc_next        : word_st;
    -- O trap tomado em EX é uma interrupção.
    signal trap_irq          : std_logic;
    -- Causa do trap tomado em EX, para o trace.
    signal ex_exc_cause      : word_st;
    -- Valor do trap tomado em EX, para o trace.
    signal ex_exc_tval       : word_st;
    -- Modo de privilégio da instrução em EX.
    signal ex_mode           : trace_mode_st;
    -- O núcleo toma uma interrupção, no lugar da instrução em EX.
    signal ex_trace_irq      : std_logic;
    -- A instrução em ID espera: conferência da PMP depois de uma escrita nela, ou o codificador de trace.
    signal id_serialize      : std_logic;
    -- Pulso de interrupção junto dos dados em WB.
    signal trace_irq         : std_logic;
    -- A instrução em EX gera uma exceção síncrona, tratada em mtvec ou apenas sinalizada (sem Zicsr).
    signal ex_trace_trap     : std_logic;
    -- A instrução em WB gerou uma exceção (pulso de um ciclo, TRACE).
    signal trace_trap        : std_logic;
    -- Primeiro ciclo de uma instrução válida em WB, o da retirada no registro de trace.
    signal trace_retired     : std_logic;
    -- Dados da instrução em WB levados em paralelo ao pipeline (TRACE_WB_NONE sem RVFI e sem DBG_TRACE).
    signal trace_wb          : trace_wb_t;
    -- Indica desvio condicional ou JAL tomado no estágio EX.
    signal ex_branch_taken   : std_logic;
    -- Indica salto indireto JALR tomado no estágio EX.
    signal ex_jalr_taken     : std_logic;
    -- Endereço alvo de branch condicional ou JAL calculado no estágio EX.
    signal ex_branch_target  : word_st;
    -- Endereço alvo de JALR calculado no estágio EX.
    signal ex_jalr_target    : word_st;
    -- Endereço de redirecionamento prioritário (mepc, PC + 4 ou mtvec) do estágio EX.
    signal ex_redirect_pc    : word_st;
    -- Pulso de tomada de exceção síncrona gerado no estágio EX.
    signal trap_take         : std_logic;
    -- Exceção do acesso à memória no estágio MEM, de endereço ou de falha de acesso por erro da porta externa
    -- (instrução mais antiga que a de EX).
    signal mem_trap_take     : std_logic;
    -- Causa (mcause) da exceção de MEM.
    signal mem_trap_cause    : word_st;
    -- Valor de mtval da exceção de MEM.
    signal mem_trap_tval     : word_st;
    -- Validade da instrução em EX descontada a exceção de MEM, que a descarta.
    signal ex_valid_live     : std_logic;
    -- Exceção síncrona em EX ou em MEM: redireciona o PC para o vetor de traps.
    signal any_trap_take     : std_logic;
    -- Um desvio ou salto tomado deixa EX neste ciclo, sem trap.
    signal redirect_now      : std_logic;
    -- Redirecionamento registrado: vale no ciclo seguinte ao desvio, e a instrução em EX é do caminho errado.
    signal redirect_q        : std_logic := '0';
    -- Alvo do redirecionamento registrado (dado, qualificado por redirect_q).
    signal redirect_target_q : word_st    := (others => '0');
    -- Instrução em EX válida e do caminho certo, sem o cancelamento por trap de MEM.
    signal ex_valid_path     : std_logic;
    -- Instrução em MEM válida e sem exceção de endereço, liberada para a unidade de acesso desalinhado.
    signal mis_valid         : std_logic;
    -- PC da instrução em MEM trazido de EX/MEM.
    signal exmem_pc          : word_st;
    -- Campo funct3 da instrução em MEM trazido de EX/MEM.
    signal exmem_funct3      : funct3_st;
    -- O endereço em MEM é atendido pela porta direta da BOOT_MEMORY e da memória de instruções, classificado em EX e
    -- registrado em EX/MEM.
    signal exmem_is_imem     : std_logic;
    -- Resultado da ULA em EX (o endereço efetivo de um load ou store).
    signal ex_alu_result     : word_st;
    -- Endereço efetivo de um load ou store em EX, direto do somador da ULA.
    signal ex_ea             : word_st;
    -- O endereço em MEM sai pela porta externa, registrado em EX/MEM.
    signal exmem_is_sdram    : std_logic;
    -- O endereço de MEM cai numa memória do barramento com ready próprio.
    signal exmem_is_bus_mem  : std_logic;
    -- O endereço em MEM está na memória principal, registrado em EX/MEM.
    signal exmem_in_main     : std_logic;
    -- As duas palavras de um acesso que cruza o endereço em MEM ficam na mesma região, registrado em EX/MEM.
    signal exmem_same_region : std_logic;
    -- O endereço efetivo registrado em EX/MEM aceita escrita no mapa do núcleo.
    signal exmem_ok_wr       : std_logic;
    -- O load ou store em MEM que cruza a palavra é exceção de endereço na última palavra da região (decidido em EX).
    signal exmem_ea_xlast    : std_logic;
    -- O load ou store em MEM é desalinhado, e é exceção de endereço fora da memória principal (decidido em EX).
    signal exmem_ea_unal     : std_logic;
    -- O store em MEM é exceção de endereço se a região não aceitar escrita (decidido em EX).
    signal exmem_ea_stf      : std_logic;
    -- O load ou store registrado em EX/MEM cruza a palavra, decidido em EX.
    signal exmem_cross       : std_logic;
    -- A instrução em ID/EX escreve em registrador e seguirá válida em EX/MEM (não é descartada na borda de clock).
    signal fwd_ex_ok         : std_logic;
    -- A instrução em EX/MEM escreve em registrador e seguirá válida em MEM/WB.
    signal fwd_mem_ok        : std_logic;
    -- Pulso de retirada de uma instrução em EX: válida, com o pipeline andando e sem exceção.
    signal retire_pulse      : std_logic;
    -- Pulso de retorno de exceção (MRET) gerado no estágio EX.
    signal mret_take         : std_logic;
    -- Pulso de conclusão de FENCE.I gerado no estágio EX.
    signal fencei_take       : std_logic;
    -- Conclusão de FENCE.I antes do descarte pela exceção de MEM, que invalida a cache de instruções.
    signal fencei_inval      : std_logic;

    -- =========================================================================
    -- Sinais do Registrador EX/MEM -> Estágio MEM e Registrador MEM/WB
    -- =========================================================================
    -- Bit de validade registrado em EX/MEM.
    signal exmem_valid      : std_logic;
    -- Resultado do estágio EX (endereço de memória ou dado) registrado em EX/MEM.
    signal exmem_alu_out    : word_st;
    -- Dado alinhado para escrita em memória registrado em EX/MEM.
    signal exmem_store_data : word_st;
    -- Máscara de habilitação de bytes registrada em EX/MEM.
    signal exmem_byteena    : byte_mask_st;
    -- Índice do registrador destino rd registrado em EX/MEM.
    signal exmem_rd_idx     : reg_st;
    -- Habilitação de escrita em registrador registrada em EX/MEM.
    signal exmem_we_reg     : std_logic;
    -- Habilitação de escrita na memória registrada em EX/MEM.
    signal exmem_we_dmem    : std_logic;
    -- Habilitação de leitura na memória registrada em EX/MEM.
    signal exmem_re_dmem    : std_logic;
    -- A instrução em MEM é um load com rd diferente de x0, registrado em EX/MEM.
    signal exmem_ld         : std_logic;
    -- Habilitação geral da memória registrada em EX/MEM.
    signal exmem_en_dmem    : std_logic;
    -- Modo de extensão de leitura da memória registrado em EX/MEM.
    signal exmem_ext_dmem_op : ext_dmem_op_st;
    -- Seletor de fonte de Write-Back registrado em EX/MEM.
    signal exmem_wb_sel     : wb_sel_st;

    -- =========================================================================
    -- Modo de privilégio e proteção de memória física (PMP)
    -- =========================================================================
    -- O modo corrente é M.
    signal priv_m          : std_logic;
    -- O modo que loads e stores usam é M (MPRV).
    signal data_priv_m     : std_logic;
    -- Campos pmpcfg das entradas.
    signal pmp_cfg         : pmp_cfg_array_t;
    -- pmpaddr das entradas.
    signal pmp_paddr       : pmp_word_array_t;
    -- Máscaras NAPOT das entradas.
    signal pmp_napot       : pmp_word_array_t;
    -- Alguma entrada ligada está travada.
    signal pmp_locked      : std_logic;
    -- MML e MMWP de mseccfg (Smepmp), zero sem ISA_SMEPMP.
    signal pmp_secfg       : pmp_secfg_st;
    -- A PMP nega a busca da instrução em ID: a palavra do PC (bit 0) ou a seguinte (bit 1).
    signal id_fetch_denied : std_logic_vector(1 downto 0);
    -- A mesma negação registrada em ID/EX.
    signal ex_fetch_denied : std_logic_vector(1 downto 0);
    -- A instrução em EX escreve num CSR da PMP, e a de ID espera para ser conferida depois.
    signal pmp_serialize   : std_logic;
    -- A PMP permite o acesso à memória apresentado neste ciclo.
    signal pmp_data_ok     : std_logic;
    -- O acesso em MEM precisa ser conferido e ainda não foi.
    signal pmp_wait        : std_logic;
    -- O pipeline para neste ciclo pela conferência do acesso em MEM.
    signal pmp_stall       : std_logic;
    -- O acesso em MEM já foi conferido.
    signal pmp_done_q      : std_logic := '0';
    -- Resultado registrado da conferência do acesso em MEM.
    signal pmp_ok_q        : std_logic := '0';
    -- A PMP negou o acesso em MEM.
    signal pmp_data_fault  : std_logic;
    -- A etapa 1 de um acesso desalinhado conclui neste ciclo.
    signal mis_step_done   : std_logic;
    -- O acesso em MEM tem exceção de endereço, que não espera a PMP.
    signal mem_ea_trap     : std_logic;
    -- A memória avança e o acesso não espera a conferência da PMP (a etapa 1 de um acesso desalinhado só conclui
    -- assim).
    signal mem_advance_ok  : std_logic;
    -- O acesso a dados em MEM pode ser negado: o modo dele é abaixo de M ou há entrada travada, registrado.
    signal pmp_active_q    : std_logic := '0';

    -- =========================================================================
    -- Sinais do Registrador MEM/WB -> Estágio WB
    -- =========================================================================
    -- Bit de validade registrado em MEM/WB.
    signal memwb_valid      : std_logic;
    -- Resultado da ULA/execução registrado em MEM/WB.
    signal memwb_alu_out    : word_st;
    -- Índice do registrador destino rd registrado em MEM/WB.
    signal memwb_rd_idx     : reg_st;
    -- Habilitação de escrita em registrador registrada em MEM/WB.
    signal memwb_we_reg     : std_logic;
    -- Modo de extensão de leitura da memória registrado em MEM/WB.
    signal memwb_ext_dmem_op : ext_dmem_op_st;
    -- Seletor de fonte de Write-Back registrado em MEM/WB.
    signal memwb_wb_sel     : wb_sel_st;

    -- =========================================================================
    -- Sinais do Estágio WB -> Realimentação para ID (RegFile) e EX (Forwarding)
    -- =========================================================================
    -- Habilitação final de escrita no banco de registradores.
    signal wb_we         : std_logic;
    -- Índice final do registrador destino rd para escrita no RegFile.
    signal wb_rd         : reg_st;
    -- Dado de 32 bits selecionado no estágio WB, como a memória o entrega neste ciclo.
    signal wb_data_raw   : word_st;
    -- Próximo valor de wb_repeat: o ciclo atual é um stall de EX/MEM (base_run = '0').
    signal wb_repeat_nxt : std_logic;
    -- Indica que o ciclo anterior foi um stall de EX/MEM (base_run = '0'): WB repete a instrução.
    signal wb_repeat     : std_logic;
    -- Dado entregue por WB no ciclo anterior (o que a instrução em WB escreveu primeiro).
    signal wb_data_prev  : word_st;
    -- Dado final de 32 bits do estágio WB: o primeiro ciclo da instrução, repetido enquanto ela é segurada.
    signal wb_data       : word_st;
    -- Escrita no banco de registradores da instrução que saiu de WB no ciclo anterior (registrador WB2).
    signal wb2_we        : std_logic;
    -- Registrador destino rd da instrução em WB2.
    signal wb2_rd        : reg_st;
    -- Dado final de write-back da instrução em WB2.
    signal wb2_data      : word_st;

begin

    -- Faixas dos generics: os vetores do tratador de NMI são de instrução, então ficam alinhados a 4 bytes.
    assert nmi_vector(1 downto 0) = "00"
        report "core: nmi_vector deve ser alinhado a 4 bytes"
        severity failure;

    assert nmi_exc_vector(1 downto 0) = "00"
        report "core: nmi_exc_vector deve ser alinhado a 4 bytes"
        severity failure;

    -- Coordenação global de stalls e flushes entre os estágios.
    unit_hold     <= '1' when ex_unit_hold /= UNIT_NONE else '0';
    unit_drain    <= '1' when ex_unit_drain /= UNIT_NONE else '0';
    unit_flush    <= '1' when ex_unit_flush /= UNIT_NONE else '0';
    muldiv_stall  <= ex_unit_hold(UNIT_MULDIV);
    fencei_take   <= ex_unit_flush(UNIT_FENCEI);
    -- O trap de MEM descarta a instrução de EX, então a espera dela (multiplicador, divisor, desvio desalinhado,
    -- gatilho) não segura o ciclo do trap: com MEM/WB limpo por mem_trap_take, a instrução em WB só chega ao banco de
    -- registradores se o pipeline andar nesse ciclo.
    mem_run       <= not ((unit_hold and (not mem_trap_take)) or sdram_wait);
    mem_advance_ok <= mem_run and (not pmp_wait);
    base_run      <= mem_run and (not mis_stall) and (not pmp_stall);
    pipe_stall    <= unit_hold or sdram_wait or unit_drain or mis_stall or pmp_stall;
    pipe_run      <= base_run and (not unit_drain);
    o_mem_advance <= mem_run;
    o_ext_is_mem  <= exmem_is_bus_mem;
    o_ex_ea       <= ex_ea(addr_st'range);
    o_ext_cross   <= mis_cross;
    o_ext_store   <= exmem_we_dmem;
    -- Com CSRs, a exceção de endereço do load ou store é tomada em MEM (mem_trap_take): é de uma instrução mais
    -- antiga que a de EX, então redireciona o pipeline e descarta a instrução de EX. Sem CSRs, o endereço é
    -- conferido em EX junto das demais causas, que só são sinalizadas, e mem_trap_take fica em zero.
    ex_valid_path <= ex_valid and (not redirect_q);
    ex_valid_live <= ex_valid_path and (not mem_trap_take);
    any_trap_take <= trap_take or mem_trap_take;
    mis_valid     <= exmem_valid and (not mem_trap_take);

    -- O que acontece no modo de depuração, e a entrada nele, não é visível nas saídas de retirada, trap e trace.
    dbg_hide      <= dbg_ctrl.mode or dbg_stat.enter;
    trace_ex_trap <= ex_trace_trap and (not dbg_hide);
    trace_enter   <= any_trap_take and (not dbg_hide);

    o_trap       <= trap_sig;
    o_trap_take  <= (any_trap_take or trap_sig) and (not dbg_hide);
    -- Uma instrução do Zcmp retira uma vez, na última micro-operação.
    retire_pulse <= ex_valid_live and pipe_run and (not trap_take) and (not trap_sig) and (not ex_seq(0));

    -- Eventos do Zihpm (códigos de csr_event_consts): 1 parada de multdiv, 2 espera externa, 3 desvio tomado,
    -- 4 início de acesso desalinhado, 5 a 7 das caches e da memória de instruções, 8 parada por dependência de load,
    -- 9 operação fundida de multiplicação ou divisão.
    load_use_stall <= (not id_hdu_pc_we) and (not pipe_stall);

    proc_mis_stall_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                mis_stall_q <= '0';
            else
                mis_stall_q <= mis_stall;
            end if;
        end if;

    end process proc_mis_stall_proc;

    hpm_events <=
    (
        1      => muldiv_stall,
        2      => sdram_wait,
        3      => (ex_branch_taken or ex_jalr_taken) and pipe_run,
        4      => mis_stall and (not mis_stall_q),
        5      => i_hpm_ext_events(0),
        6      => i_hpm_ext_events(1),
        7      => i_hpm_ext_events(2),
        8      => load_use_stall,
        9      => muldiv_fused,
        others => '0'
    );
    o_retire   <= retire_pulse and (not dbg_ctrl.mode);

    -- Pc seguinte pelo fluxo de EX: um trap ou um MRET valem sobre o desvio ou o salto da mesma instrução.
    ex_pc_next <= ex_redirect_pc when (trap_take = '1' or mret_take = '1') else
                  ex_branch_target when ex_branch_taken = '1' else
                  ex_jalr_target when ex_jalr_taken = '1' else
                  ex_pc4;

    ex_trace_trap <= (trap_take and (not trap_irq)) or trap_sig;
    -- O que roda no modo de depuração chega a WB, mas não sai no RVFI nem na RHTI.
    trace_retired <= memwb_valid and (not wb_repeat) and (not trace_wb.debug);

    -- O caminho dos dados do trace existe com o RVFI (rvfi_trace) ou com o trace do processador (DBG_TRACE).
    trace_rs1    <= ex_trace_rs1 and (word_st'range => not ex_tbl(0));
    ex_is_csr    <= ex_unit(UNIT_CSR) and ex_valid;
    ex_mode      <= TRACE_MODE_MACHINE when priv_m = '1' else TRACE_MODE_USER;
    ex_trace_irq <= trap_take and trap_irq;

    gen_trace : if rvfi_trace or DBG_TRACE generate
        -- Palavra de instrução levada ao registro de trace.
        signal id_trace_insn : word_st;
    begin

        -- O registro traz a instrução como a memória a entregou; a de 16 bits, estendida com zeros.
        id_trace_insn <= x"0000" & ifid_instr(15 downto 0) when (ISA_ZCA and ifid_instr(1 downto 0) /= "11") else
                         ifid_instr;

        inst_trace_pipe : entity work.trace_pipe
            port map (
                i_clk         => i_clk,
                i_rst         => i_rst,
                i_idex_en     => pipe_run,
                i_exmem_en    => base_run,
                i_id_insn     => id_trace_insn,
                i_id_pc       => ifid_pc,
                i_id_rs1_addr => id_rs1_idx,
                i_id_rs2_addr => id_rs2_idx,
                i_id_skip     => id_seq(0),
                i_ex_rs1_data => trace_rs1,
                i_ex_rs2_data => ex_trace_rs2,
                i_ex_pc_next  => ex_pc_next,
                i_ex_ea       => ex_ea,
                i_ex_wdata    => ex_store_data,
                i_ex_wmask    => ex_store_byteena,
                i_ex_mode     => ex_mode,
                i_ex_taken    => ex_branch_taken,
                i_ex_load     => ex_re_dmem,
                i_ex_store    => ex_we_dmem,
                i_ex_mem_size => ex_funct3(1 downto 0),
                i_ex_result   => ex_final_result,
                i_ex_cause    => ex_exc_cause(4 downto 0),
                i_ex_tval     => ex_exc_tval,
                i_ex_irq      => ex_trace_irq and (not dbg_hide),
                i_mem_cause   => mem_trap_cause(4 downto 0),
                i_mem_tval    => mem_trap_tval,
                i_ex_debug    => dbg_hide,
                i_ex_retire   => retire_pulse and (not dbg_ctrl.mode),
                i_ex_trap     => trace_ex_trap,
                i_trap_enter  => trace_enter,
                i_mem_trap    => mem_trap_take and (not dbg_ctrl.mode),
                i_trap_vector => ex_redirect_pc,
                o_wb          => trace_wb,
                o_trap        => trace_trap,
                o_irq         => trace_irq
            );

    end generate gen_trace;

    gen_no_trace : if not (rvfi_trace or DBG_TRACE) generate
    begin

        trace_wb   <= TRACE_WB_NONE;
        trace_trap <= '0';
        trace_irq  <= '0';

    end generate gen_no_trace;

    gen_rvfi : if rvfi_trace generate
        -- Registro da instrução ou micro-operação, antes da junção do par.
        signal retire_record : trace_t;
    begin

        inst_trace_retire : entity work.trace_retire
            port map (
                i_wb      => trace_wb,
                i_retired => trace_retired,
                i_trap    => trace_trap,
                i_rd_we   => wb_we,
                i_rd_idx  => wb_rd,
                i_rd_data => wb_data,
                o_trace   => retire_record
            );

        gen_pair : if ISA_ZILSD generate

            inst_trace_pair : entity work.trace_pair
                port map (
                    i_clk     => i_clk,
                    i_rst     => i_rst,
                    i_wb      => trace_wb,
                    i_retired => trace_retired,
                    i_trap    => trace_trap,
                    i_irq     => trace_irq,
                    i_rd_data => wb_data,
                    i_trace   => retire_record,
                    o_trace   => o_trace
                );

        else generate
            o_trace <= retire_record;
        end generate gen_pair;

    end generate gen_rvfi;

    gen_no_rvfi : if not rvfi_trace generate
        o_trace <= TRACE_NONE;
    end generate gen_no_rvfi;

    gen_rhti : if DBG_TRACE generate

        inst_rhti_unit : entity work.rhti_unit
            port map (
                i_clk     => i_clk,
                i_rst     => i_rst,
                i_wb      => trace_wb,
                i_retired => trace_retired,
                i_trap    => trace_trap,
                i_irq     => trace_irq,
                i_rd_data => wb_data,
                i_time    => i_mtime,
                o_instr   => o_rhti,
                o_data    => o_rhti_data
            );

    end generate gen_rhti;

    gen_no_rhti : if not DBG_TRACE generate
        o_rhti      <= RHTI_INSTR_NONE;
        o_rhti_data <= RHTI_DATA_NONE;
    end generate gen_no_rhti;

    -- O desvio é resolvido em EX e aplicado no ciclo seguinte: o comparador termina num registrador, e o descarte do
    -- pipeline e a carga do PC partem dele (um ciclo a mais por desvio ou salto tomado).
    redirect_now <= (ex_branch_taken or ex_jalr_taken) and pipe_run and (not any_trap_take);

    proc_redirect_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                redirect_q <= '0';
            else
                redirect_q <= redirect_now;
            end if;
            if ex_jalr_taken = '1' then
                redirect_target_q <= ex_jalr_target;
            else
                redirect_target_q <= ex_branch_target;
            end if;
        end if;

    end process proc_redirect_proc;

    -- ---------------------------------------------------------------------------
    -- Checagem da configuração: o check_config do config_pkg falha na elaboração, antes de gerar hardware,
    -- quando as dependências entre as extensões ou o mapa de memória são inválidos, e a nota informa a ISA.
    -- ---------------------------------------------------------------------------

    id_serialize <= pmp_serialize or (i_trace_stall and to_sl(DBG_TRACE));

    gen_report : if check_config generate
    begin
        assert false
            report "ISA configurada: " & isa_string
            severity note;
    end generate gen_report;

    flush_if_id  <= redirect_q or trap_take or mem_trap_take or mret_take or
                    unit_flush or if_replay;
    flush_id_ex  <= redirect_q or trap_take or mem_trap_take or mret_take or
                    unit_flush;
    flush_ex_mem <= redirect_q or trap_take or trap_sig or mem_trap_take or (unit_drain and base_run);

    -- Validade das três instruções à frente depois da borda em que a instrução de ID entra em EX: o adiantamento
    -- é decidido já com ela e registrado em ID/EX. A exceção de EX ou de MEM (trap_take, mem_trap_take) que
    -- descarta uma delas também descarta a instrução de ID (flush_id_ex), que vira bolha e não usa o seletor,
    -- então esses termos tardios ficam fora da entrada do seletor; só o sinal de exceção sem efeito (trap_sig, sem
    -- Zicsr), que não descarta a de ID, entra aqui. WB2 só copia o write-back de WB.
    fwd_ex_ok  <= ex_we_reg and ex_valid and (not trap_sig);
    fwd_mem_ok <= exmem_we_reg and exmem_valid;

    -- =========================================================================
    -- Modo de depuração (Sdext)
    -- =========================================================================
    -- No modo de depuração o PC fica parado e IF/ID recebe as instruções do Debug Module, uma por vez. A parada e o
    -- EBREAK são decididos em EX, e a retomada reinicia a busca em dpc pelo caminho do MRET.
    gen_sdext : if ISA_SDEXT generate
        -- Instrução do Debug Module depois do filtro.
        signal filtered   : std_logic_vector(31 downto 0);
        -- A instrução oferecida é DRET.
        signal is_dret    : std_logic;
        -- A instrução oferecida é EBREAK.
        signal is_ebreak  : std_logic;
        -- Carrega a instrução do Debug Module em IF/ID.
        signal inject     : std_logic;
    begin

        inst_debug_instr_filter : entity work.debug_instr_filter
            port map (
                i_instr  => i_dbg_instr,
                o_instr  => filtered,
                o_dret   => is_dret,
                o_ebreak => is_ebreak
            );

        inst_debug_ctrl : entity work.debug_ctrl
            port map (
                i_clk          => i_clk,
                i_rst          => i_rst,
                i_haltreq      => i_dbg_haltreq,
                i_resumereq    => i_dbg_resumereq,
                i_resethaltreq => i_dbg_resethaltreq,
                i_ackhavereset => i_dbg_ackhavereset,
                i_instr_valid  => i_dbg_instr_valid,
                i_dret         => is_dret,
                i_ebreak       => is_ebreak,
                i_ifid_ready   => ifid_write_en and (not flush_if_id),
                i_ex_leave     => ex_valid_live and pipe_run,
                i_mem_leave    => base_run,
                i_enter        => dbg_stat.enter,
                i_exc          => dbg_stat.exc,
                i_step         => dbg_stat.step,
                i_step_done    => retire_pulse or any_trap_take,
                o_mode         => dbg_ctrl.mode,
                o_halt         => dbg_ctrl.halt,
                o_cause        => dbg_ctrl.cause,
                o_halt_first   => dbg_ctrl.halt_first,
                o_irq_block    => dbg_ctrl.irq_block,
                o_resume       => dbg_ctrl.resume,
                o_halted       => o_dbg_halted,
                o_running      => o_dbg_running,
                o_resumeack    => o_dbg_resumeack,
                o_havereset    => o_dbg_havereset,
                o_instr_ready  => o_dbg_instr_ready,
                o_instr_done   => o_dbg_instr_done,
                o_instr_err    => o_dbg_instr_err,
                o_inject       => inject
            );

        dbg_ctrl.data <= i_dbg_data;
        o_dbg_data    <= dbg_stat.data;
        o_dbg_data_we <= dbg_stat.data_we;

        fetch_pc_we   <= id_pc_we and (not dbg_ctrl.mode);
        ifid_in_valid <= inject when dbg_ctrl.mode = '1' else if_instr_valid;
        ifid_in_instr <= if_instr when dbg_ctrl.mode = '0' else
                         filtered when inject = '1' else
                         (others => '0');

    end generate gen_sdext;

    gen_no_sdext : if not ISA_SDEXT generate
        dbg_ctrl          <= DBG_CTRL_NONE;
        fetch_pc_we       <= id_pc_we;
        ifid_in_valid     <= if_instr_valid;
        ifid_in_instr     <= if_instr;
        o_dbg_halted      <= '0';
        o_dbg_running     <= '0';
        o_dbg_resumeack   <= '0';
        o_dbg_havereset   <= '0';
        o_dbg_instr_ready <= '0';
        o_dbg_instr_done  <= '0';
        o_dbg_instr_err   <= '0';
        o_dbg_data        <= (others => '0');
        o_dbg_data_we     <= '0';
    end generate gen_no_sdext;

    -- =========================================================================
    -- 1. Estágio IF (Instruction Fetch) + Registrador IF/ID
    -- =========================================================================
    inst_stage_if : entity work.stage_if
        generic map (
            early_fetch_addr => early_fetch_addr
        )
        port map (
            i_clk              => i_clk,
            i_rst              => i_rst,
            i_hdu_pc_we        => fetch_pc_we,
            i_pipe_run         => pipe_run,
            i_ex_branch_taken  => redirect_q,
            i_ex_jalr_taken    => '0',
            i_trap_take        => any_trap_take,
            i_mret_take        => mret_take,
            i_fencei_take      => fencei_take,
            i_ic_inval         => fencei_inval,
            i_ifid_en          => ifid_write_en,
            i_flush_if_id      => flush_if_id,
            i_ifid_pc          => ifid_pc,
            i_branch_target    => redirect_target_q,
            i_jalr_target      => ex_jalr_target,
            i_redirect_pc      => ex_redirect_pc,
            i_boot_memory_data => i_boot_memory_data,
            i_imem_data        => i_imem_data,
            i_ic_data          => i_ic_data,
            i_ic_ready         => i_ic_ready,
            o_pc               => if_pc,
            o_pc4              => if_pc4,
            o_instr            => if_instr,
            o_instr_valid      => if_instr_valid,
            o_if_addr          => o_if_addr,
            o_if_addr_nx       => o_if_addr_nx,
            o_if_rden          => o_if_rden,
            o_ic_sel           => o_ic_sel,
            o_ic_inval         => o_ic_inval,
            o_replay           => if_replay,
            i_tbl_fetch        => tbl_fetch,
            i_tbl_addr         => tbl_addr,
            o_tbl_word         => tbl_word,
            o_tbl_ready        => tbl_ready
        );

    inst_reg_if_id : entity work.reg_if_id
        port map (
            i_clk   => i_clk,
            i_rst   => i_rst,
            i_en    => ifid_write_en,
            i_flush => flush_if_id,
            i_valid => ifid_in_valid,
            i_pc    => if_pc,
            i_pc4   => if_pc4,
            i_inst  => ifid_in_instr,
            o_valid => ifid_valid,
            o_pc    => ifid_pc,
            o_pc4   => ifid_pc4,
            o_inst  => ifid_instr
        );

    -- =========================================================================
    -- 2. Estágio ID (Instruction Decode) + Registrador ID/EX
    -- =========================================================================
    inst_stage_id : entity work.stage_id
        port map (
            i_clk          => i_clk,
            i_rst          => i_rst,
            i_ifid_valid   => ifid_valid,
            i_instr        => ifid_instr,
            i_wb_we        => wb2_we,
            i_wb_rd        => wb2_rd,
            i_wb_data      => wb2_data,
            i_mem_rd       => exmem_rd_idx,
            i_mem_we_reg   => fwd_mem_ok,
            i_memwb_rd     => memwb_rd_idx,
            i_memwb_we_reg => wb_we,
            i_mem_ld       => exmem_ld,
            i_ex_rd        => ex_rd_idx(reg_st'range),
            i_ex_we_reg    => fwd_ex_ok,
            i_ex_ld        => ex_ld,
            i_pipe_stall   => pipe_stall,
            i_serialize    => id_serialize,
            o_pc_we        => id_pc_we,
            o_ifid_we      => ifid_write_en,
            o_idex_valid   => id_valid_out,
            o_rs1_idx      => id_rs1_idx,
            o_rs2_idx      => id_rs2_idx,
            o_rd_idx       => id_rd_idx,
            o_rs1_val      => id_rs1_val,
            o_rs2_val      => id_rs2_val,
            o_imm          => id_imm,
            o_sel_pc4_alu  => id_sel_pc4_alu,
            o_wb_sel       => id_wb_sel,
            o_we_reg       => id_we_reg,
            o_ext_dmem_op   => id_ext_dmem_op,
            o_sel_rs2_imm  => id_sel_rs2_imm,
            o_sel_pc_rs1   => id_sel_pc_rs1,
            o_alu_op       => id_alu_op,
            o_alu_sel      => id_alu_sel,
            o_fwd_rs1      => id_fwd_rs1,
            o_fwd_rs2      => id_fwd_rs2,
            o_unit         => id_unit,
            o_sysf         => id_sysf,
            o_seq          => id_seq,
            i_jvt          => csr_jvt,
            i_older_csr    => ex_is_csr,
            i_tbl_word     => tbl_word,
            i_tbl_ready    => tbl_ready,
            i_tbl_denied   => tbl_denied,
            o_tbl_fetch    => tbl_fetch,
            o_tbl_addr     => tbl_addr,
            o_tbl          => id_tbl,
            o_hdu_pc_we    => id_hdu_pc_we,
            i_flush        => flush_if_id,
            o_illegal      => id_illegal,
            o_we_dmem      => id_we_dmem,
            o_re_dmem      => id_re_dmem,
            o_en_dmem      => id_en_dmem,
            o_opcode       => id_opcode,
            o_funct3       => id_funct3
        );

    inst_reg_id_ex : entity work.reg_id_ex
        port map (
            i_clk         => i_clk,
            i_rst         => i_rst,
            i_en          => pipe_run,
            i_flush       => flush_id_ex,
            i_valid       => id_valid_out,
            i_pc          => ifid_pc,
            i_pc4         => ifid_pc4,
            i_rs1         => id_rs1_idx,
            i_rd          => id_rd_idx,
            i_rs1_val     => id_rs1_val,
            i_rs2_val     => id_rs2_val,
            i_imm         => id_imm,
            i_sel_pc4_alu => id_sel_pc4_alu,
            i_wb_sel      => id_wb_sel,
            i_we_reg      => id_we_reg,
            i_ext_dmem_op  => id_ext_dmem_op,
            i_sel_rs2_imm => id_sel_rs2_imm,
            i_sel_pc_rs1  => id_sel_pc_rs1,
            i_alu_op      => id_alu_op,
            i_alu_sel     => id_alu_sel,
            i_fwd_rs1     => id_fwd_rs1,
            i_fwd_rs2     => id_fwd_rs2,
            i_unit        => id_unit,
            i_sysf        => id_sysf,
            i_seq         => id_seq,
            i_tbl         => id_tbl,
            i_fetch_denied => id_fetch_denied,
            i_illegal     => id_illegal,
            i_we_dmem     => id_we_dmem,
            i_re_dmem     => id_re_dmem,
            i_en_dmem     => id_en_dmem,
            i_opcode      => id_opcode,
            i_funct3      => id_funct3,
            o_valid       => ex_valid,
            o_pc          => ex_pc,
            o_pc4         => ex_pc4,
            o_rs1         => ex_rs1_idx,
            o_rd          => ex_rd_idx,
            o_rs1_val     => ex_rs1_val,
            o_rs2_val     => ex_rs2_val,
            o_imm         => ex_imm,
            o_sel_pc4_alu => ex_sel_pc4_alu,
            o_wb_sel      => ex_wb_sel,
            o_we_reg      => ex_we_reg,
            o_ext_dmem_op  => ex_ext_dmem_op,
            o_sel_rs2_imm => ex_sel_rs2_imm,
            o_sel_pc_rs1  => ex_sel_pc_rs1,
            o_alu_op      => ex_alu_op,
            o_alu_sel     => ex_alu_sel,
            o_fwd_rs1     => ex_fwd_rs1,
            o_fwd_rs2     => ex_fwd_rs2,
            o_unit        => ex_unit,
            o_sysf        => ex_sysf,
            o_seq         => ex_seq,
            o_tbl         => ex_tbl,
            o_fetch_denied => ex_fetch_denied,
            o_illegal     => ex_illegal,
            o_we_dmem     => ex_we_dmem,
            o_re_dmem     => ex_re_dmem,
            o_ld          => ex_ld,
            o_en_dmem     => ex_en_dmem,
            o_opcode      => ex_opcode,
            o_funct3      => ex_funct3
        );

    -- =========================================================================
    -- 3. Estágio EX (Execute) + Registrador EX/MEM
    -- =========================================================================
    inst_stage_ex : entity work.stage_ex
        generic map (
            tick_cycles   => tick_cycles,
            hpm_counters  => hpm_counters,
            hpm_width     => hpm_width,
            time_external => time_external,
            nmi_vector     => nmi_vector,
            nmi_exc_vector => nmi_exc_vector
        )
        port map (
            i_nmi             => i_nmi,
            i_fetch_denied    => ex_fetch_denied,
            o_priv_m          => priv_m,
            o_data_priv_m     => data_priv_m,
            o_pmp_cfg         => pmp_cfg,
            o_pmp_paddr       => pmp_paddr,
            o_pmp_napot       => pmp_napot,
            o_pmp_locked      => pmp_locked,
            o_pmp_secfg       => pmp_secfg,
            i_hpm_events      => hpm_events,
            i_irq_software    => i_irq_software,
            i_mtime           => i_mtime,
            i_irq_timer       => i_irq_timer,
            i_irq_external    => i_irq_external,
            i_clk             => i_clk,
            i_rst             => i_rst,
            i_base_run        => base_run,
            i_pipe_run        => pipe_run,
            i_valid           => ex_valid_live,
            i_valid_raw       => ex_valid_path,
            i_mem_trap_take   => mem_trap_take,
            i_mem_trap_cause  => mem_trap_cause,
            i_mem_trap_pc     => exmem_pc,
            i_mem_trap_tval   => mem_trap_tval,
            i_retire          => retire_pulse,
            i_pc              => ex_pc,
            i_pc4             => ex_pc4,
            i_rs1_idx         => ex_rs1_idx,
            i_rd_idx          => ex_rd_idx,
            i_rs1_val         => ex_rs1_val,
            i_rs2_val         => ex_rs2_val,
            i_imm             => ex_imm,
            i_sel_pc4_alu     => ex_sel_pc4_alu,
            i_sel_rs2_imm     => ex_sel_rs2_imm,
            i_sel_pc_rs1      => ex_sel_pc_rs1,
            i_alu_op          => ex_alu_op,
            i_alu_sel         => ex_alu_sel,
            i_unit            => ex_unit,
            i_sysf            => ex_sysf,
            i_seq_atomic      => ex_seq(1),
            i_tbl_fault       => ex_tbl(1),
            i_illegal         => ex_illegal,
            i_opcode          => ex_opcode,
            i_funct3          => ex_funct3,
            i_fwd_rs1         => ex_fwd_rs1,
            i_fwd_rs2         => ex_fwd_rs2,
            i_exmem_alu_out   => exmem_alu_out,
            i_memwb_alu_out   => memwb_alu_out,
            i_wb2_data        => wb2_data,
            i_dc_done         => i_dc_done,
            o_alu_result      => ex_alu_result,
            o_ea              => ex_ea,
            o_final_result    => ex_final_result,
            o_fwd_rs1_val     => ex_trace_rs1,
            o_fwd_rs2_val     => ex_trace_rs2,
            o_store_data      => ex_store_data,
            o_store_byte_mask => ex_store_byteena,
            o_branch_taken    => ex_branch_taken,
            o_jalr_taken      => ex_jalr_taken,
            o_branch_target   => ex_branch_target,
            o_jalr_target     => ex_jalr_target,
            o_redirect_pc     => ex_redirect_pc,
            o_trap_take       => trap_take,
            o_trap_irq        => trap_irq,
            o_exc_cause       => ex_exc_cause,
            o_exc_tval        => ex_exc_tval,
            o_trap_sig        => trap_sig,
            o_trap_sig_cause  => o_trap_cause,
            o_trap_sig_pc     => o_trap_pc,
            o_mret_take       => mret_take,
            o_fencei_inval    => fencei_inval,
            o_dc_flush        => o_dc_flush,
            o_unit_hold       => ex_unit_hold,
            o_unit_drain      => ex_unit_drain,
            o_unit_flush      => ex_unit_flush,
            o_muldiv_fused    => muldiv_fused,
            o_jvt             => csr_jvt,
            i_dbg             => dbg_ctrl,
            o_dbg             => dbg_stat
        );

    inst_reg_ex_mem : entity work.reg_ex_mem
        port map (
            i_clk         => i_clk,
            i_rst         => i_rst,
            i_en          => base_run,
            i_flush       => flush_ex_mem,
            i_valid       => ex_valid_live,
            i_pc          => ex_pc,
            i_funct3      => ex_funct3,
            i_alu_out     => ex_final_result,
            i_ea          => ex_ea,
            i_store_data  => ex_store_data,
            i_byte_mask   => ex_store_byteena,
            i_rd          => ex_rd_idx(reg_st'range),
            i_we_reg      => ex_we_reg,
            i_we_dmem     => ex_we_dmem,
            i_re_dmem     => ex_re_dmem,
            i_en_dmem     => ex_en_dmem,
            i_ext_dmem_op  => ex_ext_dmem_op,
            i_wb_sel      => ex_wb_sel,
            o_valid       => exmem_valid,
            o_alu_out     => exmem_alu_out,
            o_store_data  => exmem_store_data,
            o_byte_mask   => exmem_byteena,
            o_rd          => exmem_rd_idx,
            o_we_reg      => exmem_we_reg,
            o_we_ok       => open,
            o_we_dmem     => exmem_we_dmem,
            o_re_dmem     => exmem_re_dmem,
            o_ld          => exmem_ld,
            o_en_dmem     => exmem_en_dmem,
            o_ext_dmem_op  => exmem_ext_dmem_op,
            o_wb_sel      => exmem_wb_sel,
            o_pc          => exmem_pc,
            o_funct3      => exmem_funct3,
            o_is_imem     => exmem_is_imem,
            o_is_sdram    => exmem_is_sdram,
            o_is_bus_mem  => exmem_is_bus_mem,
            o_in_main     => exmem_in_main,
            o_same_region => exmem_same_region,
            o_ok_wr       => exmem_ok_wr,
            o_cross       => exmem_cross,
            o_ea_xlast    => exmem_ea_xlast,
            o_ea_unal     => exmem_ea_unal,
            o_ea_stf      => exmem_ea_stf
        );

    -- =========================================================================
    -- 4. Estágio MEM (Memory Access) + Registrador MEM/WB
    -- =========================================================================
    inst_misaligned_unit : entity work.misaligned_unit
        generic map (
            flags_registered => true
        )
        port map (
            i_is_sdram   => exmem_is_sdram,
            i_cross_flag => exmem_cross,
            i_clk        => i_clk,
            i_rst        => i_rst,
            i_valid      => mis_valid,
            i_en         => exmem_en_dmem,
            i_re         => exmem_re_dmem,
            i_we         => exmem_we_dmem,
            i_ext_op     => exmem_ext_dmem_op,
            i_byte_mask  => exmem_byteena,
            i_addr       => exmem_alu_out,
            i_store_data => exmem_store_data,
            i_ready      => i_ext_ready,
            i_advance    => mem_advance_ok,
            i_base_run   => base_run,
            i_dmem_rdata => i_dmem_rdata,
            i_ext_rdata  => i_ext_rdata,
            o_cross      => mis_cross,
            o_stall      => mis_stall,
            o_addr       => mis_addr,
            o_data       => mis_data,
            o_mask       => mis_mask,
            o_first_word => mis_first_word,
            o_step_done  => mis_step_done
        );

    -- A unidade de acesso desalinhado apresenta o endereço do EX/MEM fora da etapa 2, então o endereço da memória
    -- sai dela sem selecionar por mis_cross, que depende da exceção de endereço.
    mem_addr  <= mis_addr;
    mem_wdata <= mis_data when mis_cross = '1' else exmem_store_data;
    mem_mask  <= mis_mask when mis_cross = '1' else exmem_byteena;

    inst_stage_mem : entity work.stage_mem
        generic map (
            check_ea         => ISA_ZICSR,
            flags_registered => true,
            ea_ok_registered => true
        )
        port map (
            i_pmp_wait     => pmp_wait,
            i_pmp_fault    => pmp_data_fault,
            i_pmp_tval     => mis_addr,
            o_ea_trap      => mem_ea_trap,
            i_flag_ok_wr   => exmem_ok_wr,
            i_flag_xlast   => exmem_ea_xlast,
            i_flag_unal    => exmem_ea_unal,
            i_flag_stf     => exmem_ea_stf,
            i_flag_imem    => exmem_is_imem,
            i_flag_sdram   => exmem_is_sdram,
            i_flag_main    => exmem_in_main,
            i_flag_same    => exmem_same_region,
            i_valid        => exmem_valid,
            i_alu_out      => mem_addr,
            i_ea           => exmem_alu_out,
            i_funct3       => exmem_funct3,
            i_store_data   => mem_wdata,
            i_byte_mask    => mem_mask,
            i_we_dmem      => exmem_we_dmem,
            i_re_dmem      => exmem_re_dmem,
            i_en_dmem      => exmem_en_dmem,
            i_ext_ready    => i_ext_ready,
            i_ext_error    => i_ext_error,
            o_imem_addr2   => o_imem_addr2,
            o_imem_rden2   => o_imem_rden2,
            o_dmem_addr    => o_dmem_addr,
            o_dmem_wdata   => o_dmem_wdata,
            o_dmem_en      => o_dmem_en,
            o_dmem_wren    => o_dmem_wren,
            o_dmem_rden    => o_dmem_rden,
            o_dmem_byteena => o_dmem_byteena,
            o_ext_addr     => o_ext_addr,
            o_ext_wdata    => o_ext_wdata,
            o_ext_byteena  => o_ext_byteena,
            o_ext_rden     => o_ext_rden,
            o_ext_wren     => o_ext_wren,
            o_ext_wait     => sdram_wait,
            o_trap_take    => mem_trap_take,
            o_trap_cause   => mem_trap_cause,
            o_trap_tval    => mem_trap_tval
        );

    -- =========================================================================
    -- Proteção de memória física (PMP)
    -- =========================================================================
    -- A busca é conferida em ID, sobre o PC registrado em IF/ID, e o resultado segue registrado para EX: o estágio IF
    -- não muda. O acesso a dados é conferido em MEM, num ciclo a mais, e só quando pode ser negado (abaixo do modo M,
    -- ou com alguma entrada travada).

    gen_pmp : if PRIV_PMP_ENTRIES > 0 generate

        inst_pmp_fetch : entity work.pmp_fetch
            port map (
                i_pc     => ifid_pc,
                i_pc4    => ifid_pc4,
                i_cfg    => pmp_cfg,
                i_paddr  => pmp_paddr,
                i_napot  => pmp_napot,
                i_priv_m => priv_m,
                i_secfg  => pmp_secfg,
                o_denied => id_fetch_denied
            );

        -- A entrada da tabela do Zcmt é uma busca de instrução: permissão X no modo corrente (o MPRV não vale), na
        -- palavra de tbl_addr. Sem Zcmt o endereço é zero e a resposta não é lida.
        gen_pmp_tbl : if ISA_ZCMT generate

            inst_pmp_tbl : entity work.pmp_check
                port map (
                    i_addr    => tbl_addr,
                    i_cfg     => pmp_cfg,
                    i_paddr   => pmp_paddr,
                    i_napot   => pmp_napot,
                    i_priv_m  => priv_m,
                    i_read    => '0',
                    i_write   => '0',
                    i_exec    => '1',
                    i_secfg   => pmp_secfg,
                    o_allowed => tbl_allowed
                );

            tbl_denied <= not tbl_allowed;

        else generate
            tbl_allowed <= '1';
            tbl_denied  <= '0';
        end generate gen_pmp_tbl;

        inst_pmp_data : entity work.pmp_check
            port map (
                i_addr    => mis_addr,
                i_cfg     => pmp_cfg,
                i_paddr   => pmp_paddr,
                i_napot   => pmp_napot,
                i_priv_m  => data_priv_m,
                i_read    => exmem_re_dmem,
                i_write   => exmem_we_dmem and (not exmem_re_dmem),
                i_exec    => '0',
                i_secfg   => pmp_secfg,
                o_allowed => pmp_data_ok
            );

        -- pmpcfg e pmpaddr ocupam 0x3A0 a 0x3EF; o mseccfg da Smepmp também muda o que a busca pode executar.
        pmp_serialize   <= '1' when (ex_valid = '1' and ex_unit(UNIT_CSR) = '1' and
                                        (ex_imm(11 downto 7) = "00111" or
                                            (ISA_SMEPMP and ex_imm(11 downto 0) = ADDR_MSECCFG))) else
                           '0';

        -- O modo e as travas só mudam por um trap, um MRET ou uma escrita de CSR, que chegam a MEM depois de dois
        -- ciclos, então o registrador de uma borda já vale quando a instrução seguinte entra em MEM.
        pmp_wait       <= exmem_valid and (exmem_re_dmem or exmem_we_dmem) and pmp_active_q and (not pmp_done_q);
        pmp_stall      <= pmp_wait and (not mem_ea_trap);
        pmp_data_fault <= pmp_done_q and (not pmp_ok_q) and (exmem_re_dmem or exmem_we_dmem);

        proc_pmp_wait : process (i_clk) is
        begin

            if rising_edge(i_clk) then
                pmp_active_q <= (not data_priv_m) or pmp_locked;
                -- A conferência vale até a instrução deixar MEM ou passar à segunda palavra.
                if i_rst = '1' or base_run = '1' or mis_step_done = '1' then
                    pmp_done_q <= '0';
                elsif pmp_wait = '1' then
                    pmp_done_q <= '1';
                end if;
                if pmp_wait = '1' then
                    pmp_ok_q <= pmp_data_ok;
                end if;
            end if;

        end process proc_pmp_wait;

    end generate gen_pmp;

    gen_no_pmp : if PRIV_PMP_ENTRIES = 0 generate
        pmp_data_ok     <= '1';
        id_fetch_denied <= "00";
        pmp_serialize   <= '0';
        pmp_wait        <= '0';
        pmp_active_q    <= '0';
        pmp_stall       <= '0';
        pmp_done_q      <= '0';
        pmp_ok_q        <= '1';
        pmp_data_fault  <= '0';
        tbl_allowed     <= '1';
        tbl_denied      <= '0';
    end generate gen_no_pmp;

    inst_reg_mem_wb : entity work.reg_mem_wb
        port map (
            i_clk        => i_clk,
            i_rst        => i_rst,
            i_en         => base_run,
            i_flush      => mem_trap_take,
            i_valid      => exmem_valid,
            i_alu_out    => exmem_alu_out,
            i_rd         => exmem_rd_idx,
            i_we_reg     => exmem_we_reg,
            i_ext_dmem_op => exmem_ext_dmem_op,
            i_wb_sel     => exmem_wb_sel,
            o_valid      => memwb_valid,
            o_alu_out    => memwb_alu_out,
            o_rd         => memwb_rd_idx,
            o_we_reg     => memwb_we_reg,
            o_we_ok      => open,
            o_ext_dmem_op => memwb_ext_dmem_op,
            o_wb_sel     => memwb_wb_sel,
            o_is_imem    => memwb_is_imem,
            o_is_sdram   => memwb_is_sdram,
            o_is_cross   => memwb_is_cross,
            o_is_beyond  => memwb_is_beyond,
            o_ext_off    => memwb_ext_off,
            o_cross_sel  => memwb_cross_sel
        );

    -- =========================================================================
    -- 5. Estágio WB (Write-Back)
    -- =========================================================================
    inst_stage_wb : entity work.stage_wb
        port map (
            i_valid      => memwb_valid,
            i_alu_out    => memwb_alu_out,
            i_rd_idx     => memwb_rd_idx,
            i_we_reg     => memwb_we_reg,
            i_ext_dmem_op => memwb_ext_dmem_op,
            i_wb_sel     => memwb_wb_sel,
            i_is_imem    => memwb_is_imem,
            i_is_sdram   => memwb_is_sdram,
            i_is_cross   => memwb_is_cross,
            i_is_beyond  => memwb_is_beyond,
            i_ext_off    => memwb_ext_off,
            i_cross_sel  => memwb_cross_sel,
            i_imem_data2 => i_imem_data2,
            i_dmem_rdata => i_dmem_rdata,
            i_first_word => mis_first_word,
            i_ext_rdata  => i_ext_rdata,
            o_wb_we      => wb_we,
            o_wb_rd      => wb_rd,
            o_wb_data    => wb_data_raw
        );

    -- A instrução em WB é segurada enquanto base_run = '0' e oferece o seu dado a cada ciclo desse stall. A memória
    -- síncrona, porém, passa a responder ao endereço da instrução parada em MEM, então o dado de um load em WB só vale
    -- no primeiro ciclo. Os ciclos seguintes repetem o dado do ciclo anterior (wb_data_prev). O banco de registradores
    -- só é escrito pelo registrador WB2, que avança com base_run.
    wb_repeat_nxt <= not base_run;

    inst_wb_repeat_ff : entity work.flip_flop
        port map (
            i_d      => wb_repeat_nxt,
            o_d      => wb_repeat,
            i_enable => '1',
            i_clk    => i_clk,
            i_rst    => i_rst
        );

    inst_wb_data_prev_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => '1',
            i_d      => wb_data,
            o_d      => wb_data_prev
        );

    -- O banco de registradores é escrito e o adiantamento é feito a partir do registrador WB2: o dado alinhado
    -- de um load fica pronto em WB e só sai dali para o resto do pipeline registrado, o que tira o alinhamento
    -- do caminho de adiantamento. Um load seguido de uma instrução dependente espera por isso um ciclo a mais.
    -- WB2 avança junto de MEM/WB (base_run), para que uma parada não troque a instrução que o adiantamento vê.
    inst_wb2_we_ff : entity work.flip_flop
        port map (
            i_d      => wb_we,
            o_d      => wb2_we,
            i_enable => base_run,
            i_clk    => i_clk,
            i_rst    => i_rst
        );

    inst_wb2_rd_reg : entity work.generic_register
        generic map (
            data_width => reg_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => base_run,
            i_d      => wb_rd,
            o_d      => wb2_rd
        );

    inst_wb2_data_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => base_run,
            i_d      => wb_data,
            o_d      => wb2_data
        );

    inst_mux_wb_data : entity work.mux_2x1
        generic map (
            data_width => word_st'length
        )
        port map (
            i_d0  => wb_data_raw,
            i_d1  => wb_data_prev,
            i_sel => wb_repeat,
            o_d   => wb_data
        );

end architecture rtl;
