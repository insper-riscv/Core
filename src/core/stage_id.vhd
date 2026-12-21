-- =============================================================================
-- Estágio ID (Instruction Decode) do Pipeline RV32
--
-- Encapsula a decodificação de instruções, leitura/escrita no banco de
-- registradores e detecção de hazards no segundo estágio do pipeline:
--   1. Decodificador mestre (decode_hub), que junta o RV32I e o decodificador de
--      cada extensão habilitada.
--   2. Extensor de imediatos de 32 bits (extender_imm).
--   3. Banco de 32 (RV32I) ou 16 (RV32E) registradores de uso geral (reg_file), recebendo a escrita
--      vinda do estágio WB.
--   4. Comparação e seleção do adiantamento (forwarding_match e forwarding_unit), cujo
--      resultado o ID/EX registra para o estágio EX.
--   5. Unidade de detecção de hazards de load-use e stall de unidades
--      multiciclo (hazard_detection_unit) e mux de inserção de bolha (bubble_mux).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.ext_imm_consts.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.trap_consts.all;
use work.alu_consts.all;
use work.fwd_consts.all;
use work.zilsd_consts.all;
use work.decode_pkg.all;

entity stage_id is
    port (
        -- Sinal de clock principal do processador.
        i_clk           : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst           : in    std_logic;
        -- Bit de validade da instrução presente no registrador IF/ID.
        i_ifid_valid    : in    std_logic;
        -- Palavra de instrução presente no registrador IF/ID: a de 32 bits, ou a de 16 bits nos bits [15:0].
        i_instr         : in    word_st;
        -- Habilitação de escrita no banco de registradores vinda do estágio WB.
        i_wb_we         : in    std_logic;
        -- Endereço do registrador destino rd vindo do estágio WB.
        i_wb_rd         : in    reg_st;
        -- Dado de 32 bits a ser escrito no banco de registradores vindo do estágio WB.
        i_wb_data       : in    word_st;
        -- Endereço do registrador destino rd da instrução no estágio MEM (para detecção load-use).
        i_mem_rd        : in    reg_st;
        -- A instrução no estágio MEM escreverá em registrador e continuará válida em MEM/WB (para o adiantamento).
        i_mem_we_reg    : in    std_logic;
        -- Registrador destino rd da instrução no estágio WB (para o adiantamento).
        i_memwb_rd      : in    reg_st;
        -- A instrução no estágio WB escreverá em registrador e continuará válida em WB2 (para o adiantamento).
        i_memwb_we_reg  : in    std_logic;
        -- A instrução no estágio MEM é um load com registrador destino diferente de x0 (registrado em EX/MEM).
        i_mem_ld        : in    std_logic;
        -- Endereço do registrador destino rd da instrução no estágio EX (para detecção load-use).
        i_ex_rd         : in    reg_st;
        -- A instrução no estágio EX escreverá em registrador e continuará válida em EX/MEM (para o adiantamento).
        i_ex_we_reg     : in    std_logic;
        -- A instrução no estágio EX é um load com registrador destino diferente de x0 (registrado em ID/EX).
        i_ex_ld         : in    std_logic;
        -- Indica stall global vindo dos estágios posteriores (multdiv, SDRAM ou FENCE.I).
        i_pipe_stall    : in    std_logic;
        -- Segura a instrução em ID enquanto a instrução em EX muda o que vale para a busca dela (escrita na PMP).
        i_serialize     : in    std_logic := '0';
        -- O IF/ID é descartado neste ciclo (a sequência do Zcmp recomeça do início).
        i_flush         : in    std_logic := '0';
        -- Micro-operação do Zcmp ou do Zilsd (bit 1) e há outras depois dela (bit 0).
        o_seq           : out   std_logic_vector(1 downto 0);
        -- Base da tabela de saltos do Zcmt (jvt com o modo em zero).
        i_jvt           : in    word_st := (others => '0');
        -- Há uma instrução CSR mais antiga em EX, que pode escrever jvt.
        i_older_csr     : in    std_logic := '0';
        -- Palavra lida pela porta de instruções no endereço o_tbl_addr.
        i_tbl_word      : in    word_st := (others => '0');
        -- A palavra de i_tbl_word é a de o_tbl_addr.
        i_tbl_ready     : in    std_logic := '0';
        -- A proteção de memória nega a busca de o_tbl_addr (PMP).
        i_tbl_denied    : in    std_logic := '0';
        -- A porta de instruções deve ler o_tbl_addr (entrada da tabela do Zcmt).
        o_tbl_fetch     : out   std_logic;
        -- Endereço da entrada da tabela do Zcmt.
        o_tbl_addr      : out   word_st;
        -- A instrução é o salto de cm.jt ou cm.jalt (bit 0) e a busca da entrada falhou (bit 1).
        o_tbl           : out   std_logic_vector(1 downto 0);
        -- Habilitação de escrita do PC da HDU, sem as paradas dos sequenciadores (para o contador de load-use).
        o_hdu_pc_we     : out   std_logic;
        -- Habilitação de escrita do PC gerada pela HDU para o estágio IF.
        o_pc_we         : out   std_logic;
        -- Habilitação de escrita do registrador IF/ID gerada pela HDU.
        o_ifid_we       : out   std_logic;
        -- Bit de validade filtrado (anulado em caso de bolha) para o registrador ID/EX.
        o_idex_valid    : out   std_logic;
        -- Índice do registrador fonte rs1 extraído da instrução.
        o_rs1_idx       : out   reg_field_st;
        -- Índice do registrador fonte rs2 extraído da instrução.
        o_rs2_idx       : out   reg_field_st;
        -- Índice do registrador destino rd extraído da instrução.
        o_rd_idx        : out   reg_field_st;
        -- Valor de 32 bits lido da porta rs1 do banco de registradores.
        o_rs1_val       : out   word_st;
        -- Valor de 32 bits lido da porta rs2 do banco de registradores.
        o_rs2_val       : out   word_st;
        -- Imediato estendido para 32 bits.
        o_imm           : out   word_st;
        -- Seletor entre resultado de execução e PC + 4 no estágio EX.
        o_sel_pc4_alu   : out   std_logic;
        -- Seletor da fonte de Write-Back para o registrador destino.
        o_wb_sel        : out   wb_sel_st;
        -- Habilitação de escrita no banco de registradores (filtrada pelo bubble_mux).
        o_we_reg        : out   std_logic;
        -- Modo de extensão de leitura da memória de dados.
        o_ext_dmem_op    : out   ext_dmem_op_st;
        -- Seletor entre rs2 ('0') e imediato ('1') para o segundo operando da ULA.
        o_sel_rs2_imm   : out   std_logic;
        -- Seletor entre PC ('0') e rs1 ('1') para o primeiro operando da ULA.
        o_sel_pc_rs1    : out   std_logic;
        -- Código de operação da ULA.
        o_alu_op        : out   alu_op_st;
        -- Seleção one-hot do resultado de dados da ULA, decodificada do código de operação.
        o_alu_sel       : out   alu_sel_st;
        -- Seletor do adiantamento de rs1 no estágio EX, já resolvido pela prioridade entre as instruções à frente.
        o_fwd_rs1       : out   fwd_sel_st;
        -- Seletor do adiantamento de rs2 no estágio EX, já resolvido pela prioridade entre as instruções à frente.
        o_fwd_rs2       : out   fwd_sel_st;
        -- Unidade que executa a instrução, um bit por unidade (record de decodificação).
        o_unit          : out   unit_st;
        -- Classes da instrução SYSTEM decodificadas em ID, para o estágio EX não decodificar: bit 0 ECALL, 1 EBREAK, 2
        -- MRET, 3 WFI, 4 instrução SYSTEM ilegal, 5 FENCE.I e 6 MNRET.
        o_sysf          : out   std_logic_vector(6 downto 0);
        -- Habilitação de escrita na memória de dados (filtrada pelo bubble_mux).
        o_we_dmem        : out   std_logic;
        -- Habilitação de leitura na memória de dados (filtrada pelo bubble_mux).
        o_re_dmem        : out   std_logic;
        -- Habilitação geral da memória de dados (filtrada pelo bubble_mux).
        o_en_dmem        : out   std_logic;
        -- Campo opcode (bits [6:0]) da instrução.
        o_opcode        : out   opcode_st;
        -- Campo funct3 (bits [14:12]) da instrução.
        o_funct3        : out   funct3_st;
        -- Instrução que nenhum decodificador reivindica, ou registrador que o RV32E não tem ('1' = ilegal).
        o_illegal       : out   std_logic
    );
end entity stage_id;

architecture rtl of stage_id is

    -- Instrução de 32 bits que o estágio decodifica: a de IF/ID, ou a expansão da de 16 bits (Zca).
    signal instr         : word_st;
    -- Alias para o campo opcode (bits [6:0]) da instrução decodificada.
    alias id_opcode     : opcode_st is instr(6 downto 0);
    -- Classes da instrução SYSTEM decodificadas em ID (ver o_sysf).
    -- Opcode que o ID entrega ao EX: o da instrução, ou o que o Zimop põe no lugar.
    signal eff_opcode    : opcode_st;
    -- Indicador de instrução do opcode SYSTEM.
    signal sys_is_system : std_logic;
    -- Indicador de instrução CSR (SYSTEM com funct3 que não é de privilégio nem reservado).
    signal sys_is_csr    : std_logic;
    -- Indicador de SYSTEM que não usa registradores de origem.
    signal sys_no_regs   : std_logic;
    -- Indicador de ECALL.
    signal sys_ecall     : std_logic;
    -- Indicador de FENCE.I.
    signal sys_fencei    : std_logic;
    -- Indicador de EBREAK.
    signal sys_ebreak    : std_logic;
    -- Indicador de MRET.
    signal sys_mret      : std_logic;
    -- Indicador de WFI.
    signal sys_wfi       : std_logic;
    -- Indicador de MNRET (só com ISA_SMRNMI).
    signal sys_mnret     : std_logic;
    -- Indicador de instrução SYSTEM ilegal.
    signal sys_illegal   : std_logic;
    -- Alias para o campo do registrador destino rd (bits [11:7]), de 5 bits.
    alias id_rd_idx      : reg_field_st is instr(11 downto 7);
    -- Alias para o campo do registrador fonte rs1 (bits [19:15]), de 5 bits.
    alias id_rs1_idx     : reg_field_st is instr(19 downto 15);
    -- Alias para o campo do registrador fonte rs2 (bits [24:20]), de 5 bits.
    alias id_rs2_idx     : reg_field_st is instr(24 downto 20);

    -- O que a instrução faz, segundo o decodificador mestre.
    signal   id_dec        : decode_t;
    -- Operação da ULA que comanda a seleção do resultado.
    signal   id_alu_sel_op : alu_op_st;
    -- Claim de cada decodificador.
    signal   id_claims     : std_logic_vector(11 downto 0);
    -- Seletor do formato de imediato.
    signal   id_ext_imm_op : ext_imm_op_st;
    -- Indica instrução do opcode SYSTEM na palavra da instrução.
    signal   sys_opcode    : std_logic;
    -- Habilitação de escrita na memória de dados antes do bubble_mux.
    signal   cu_we_dmem    : std_logic;
    -- Habilitação de leitura na memória de dados antes do bubble_mux.
    signal   cu_re_dmem    : std_logic;
    -- Casamentos de rs1 com as instruções à frente.
    signal   id_match_rs1  : fwd_match_st;
    -- Casamentos de rs2 com as instruções à frente.
    signal   id_match_rs2  : fwd_match_st;
    -- Índice do registrador rs1 no banco de registradores: os reg_st'length bits baixos do campo da instrução.
    signal   rf_rs1_idx    : reg_st;
    -- Índice do registrador rs2 no banco de registradores.
    signal   rf_rs2_idx    : reg_st;
    -- Índice do registrador rd de escrita no banco de registradores.
    signal   rf_rd_idx     : reg_st;

    -- Habilitação geral da memória de dados antes do bubble_mux.
    signal cu_en_dmem    : std_logic;
    -- Seletor de inserção de bolha gerado pela HDU.
    signal id_bubble_sel : std_logic;
    -- Indica instrução que usa, como rd, rs1 ou rs2, um registrador x16 a x31 que o RV32E não tem.
    signal id_bad_reg    : std_logic;
    -- A detecção de hazard espera o load em rs1.
    signal id_wait_rs1   : std_logic;
    -- Instrução de 32 bits da instrução de IF/ID, antes do sequenciador do Zcmp.
    signal dec_instr     : word_st;
    -- Habilitação de escrita do PC da HDU, antes da parada dos sequenciadores.
    signal hdu_pc_we     : std_logic;
    -- Habilitação de escrita do IF/ID da HDU, antes da parada dos sequenciadores.
    signal hdu_ifid_we   : std_logic;
    -- A instrução de IF/ID é do Zcmp e a micro-operação vem do sequenciador.
    signal seq_active    : std_logic;
    -- Micro-operação de 32 bits do sequenciador.
    signal seq_instr     : word_st;
    -- Há mais micro-operações depois da deste ciclo.
    signal seq_more      : std_logic;
    -- A instrução é ld ou sd (Zilsd) e a micro-operação vem do sequenciador do par.
    signal pair_active   : std_logic;
    -- Micro-operação de 32 bits do sequenciador do par.
    signal pair_instr    : word_st;
    -- Há mais uma micro-operação do par depois da deste ciclo.
    signal pair_more     : std_logic;
    -- A micro-operação do par acessa a palavra alta.
    signal pair_hi       : std_logic;
    -- Imediato estendido da instrução do ciclo.
    signal ext_imm       : word_st;
    -- A instrução de IF/ID é cm.jt ou cm.jalt e o sequenciador do Zcmt produz a de ID.
    signal tj_active     : std_logic;
    -- A entrada da tabela ainda não foi lida.
    signal tj_wait       : std_logic;
    -- jalr do salto por tabela.
    signal tj_instr      : word_st;
    -- Valor de rs1 desse jalr.
    signal tj_value      : word_st;
    -- A busca da entrada falhou.
    signal tj_fault      : std_logic;
    -- Valor de rs1 lido do banco de registradores.
    signal rf_rs1_val    : word_st;
    -- Bolha no ID/EX: a da HDU ou a espera do salto por tabela.
    signal id_hold_sel   : std_logic;
    -- Parada global ou serialização, entregue à detecção de hazards.
    signal stall_in      : std_logic;

begin

    gen_c : if ISA_ZCA generate

        inst_zc_decompressor : entity work.zc_decompressor
            port map (
                i_instr      => i_instr,
                o_instr      => dec_instr,
                o_compressed => open
            );

    else generate
        dec_instr <= i_instr;
    end generate gen_c;

    -- As instruções do Zcmp viram uma sequência de micro-operações: o IF/ID e o PC ficam parados até a última, e cada
    -- micro-operação entra no ID/EX quando a HDU deixa (sem parada).
    gen_cmp : if ISA_ZCMP generate

        inst_zcmp_sequencer : entity work.zcmp_sequencer
            port map (
                i_clk    => i_clk,
                i_rst    => i_rst,
                i_instr  => i_instr,
                i_valid  => i_ifid_valid,
                i_accept => hdu_ifid_we,
                i_flush  => i_flush,
                o_active => seq_active,
                o_instr  => seq_instr,
                o_more   => seq_more
            );

    else generate
        seq_active <= '0';
        seq_instr  <= (others => '0');
        seq_more   <= '0';
    end generate gen_cmp;

    -- ld e sd do Zilsd, já expandidos quando vêm do Zclsd, viram dois acessos de palavra, com o IF/ID e o PC
    -- parados no primeiro. O imediato da palavra alta é o da instrução mais quatro.
    gen_zilsd : if ISA_ZILSD generate
        -- Imediato da palavra alta.
        signal hi_imm : word_st;
    begin

        inst_zilsd_sequencer : entity work.zilsd_sequencer
            port map (
                i_clk    => i_clk,
                i_rst    => i_rst,
                i_instr  => dec_instr,
                i_valid  => i_ifid_valid,
                i_accept => hdu_ifid_we,
                i_flush  => i_flush,
                o_active => pair_active,
                o_instr  => pair_instr,
                o_more   => pair_more,
                o_hi     => pair_hi
            );

        inst_hi_imm_adder : entity work.adder
            generic map (
                data_width => word_st'length
            )
            port map (
                i_a => ext_imm,
                i_b => PAIR_STEP,
                o_d => hi_imm
            );

        o_imm <= hi_imm when pair_hi = '1' else
                 ext_imm;

    else generate
        pair_active <= '0';
        pair_instr  <= (others => '0');
        pair_more   <= '0';
        pair_hi     <= '0';
        o_imm       <= ext_imm;
    end generate gen_zilsd;

    -- cm.jt e cm.jalt param o IF/ID e o PC enquanto leem a entrada da tabela pela porta de instruções, e depois viram
    -- um jalr com o valor lido no lugar de rs1.
    gen_cmt : if ISA_ZCMT generate

        inst_zcmt_sequencer : entity work.zcmt_sequencer
            port map (
                i_clk        => i_clk,
                i_rst        => i_rst,
                i_instr      => i_instr,
                i_valid      => i_ifid_valid,
                i_accept     => hdu_ifid_we,
                i_flush      => i_flush,
                i_older_csr  => i_older_csr,
                i_jvt        => i_jvt,
                i_word       => i_tbl_word,
                i_word_ready => i_tbl_ready,
                i_denied     => i_tbl_denied,
                o_active     => tj_active,
                o_wait       => tj_wait,
                o_instr      => tj_instr,
                o_fetch      => o_tbl_fetch,
                o_addr       => o_tbl_addr,
                o_value      => tj_value,
                o_fault      => tj_fault
            );

    else generate
        tj_active   <= '0';
        tj_wait     <= '0';
        tj_instr    <= (others => '0');
        tj_value    <= (others => '0');
        tj_fault    <= '0';
        o_tbl_fetch <= '0';
        o_tbl_addr  <= (others => '0');
    end generate gen_cmt;

    instr       <= seq_instr when seq_active = '1' else
                   tj_instr when tj_active = '1' else
                   pair_instr when pair_active = '1' else
                   dec_instr;
    o_pc_we     <= hdu_pc_we and (not seq_more) and (not pair_more) and (not tj_wait);
    o_ifid_we   <= hdu_ifid_we and (not seq_more) and (not pair_more) and (not tj_wait);
    o_hdu_pc_we <= hdu_pc_we;
    o_seq       <= (seq_active or pair_active) & (seq_more or pair_more);
    o_tbl       <= (tj_active and tj_fault) & tj_active;
    id_hold_sel <= id_bubble_sel or tj_wait;
    o_rs1_val   <= tj_value when tj_active = '1' else rf_rs1_val;

    o_rs1_idx <= id_rs1_idx;
    o_rs2_idx <= id_rs2_idx;
    o_rd_idx  <= id_rd_idx;

    inst_decode_hub : entity work.decode_hub
        port map (
            i_instr       => instr,
            o_dec         => id_dec,
            o_alu_sel_op  => id_alu_sel_op,
            o_claims      => id_claims,
            o_ext_imm_op  => id_ext_imm_op,
            o_sel_pc4_alu => o_sel_pc4_alu,
            o_wb_sel      => o_wb_sel,
            o_ext_dmem_op  => o_ext_dmem_op,
            o_sel_rs2_imm => o_sel_rs2_imm,
            o_we_dmem     => cu_we_dmem,
            o_re_dmem     => cu_re_dmem,
            o_en_dmem     => cu_en_dmem,
            o_funct3      => o_funct3
        );

    -- Dois decodificadores na mesma instrução são colisão de codificação. A checagem é na borda do clock, com a
    -- decodificação já assentada.
    proc_claims_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            assert i_rst /= '0' or i_ifid_valid /= '1' or at_most_one(id_claims)
                report "decode_hub: a instrucao foi reivindicada por mais de um decodificador"
                severity failure;
        end if;

    end process proc_claims_proc;

    o_unit <= id_dec.unit;

    stall_in <= i_pipe_stall or i_serialize;

    -- No RV32E o bit mais alto de cada campo de registrador usado precisa ser zero.
    id_bad_reg  <= '1' when (RVE and
                                ((id_dec.uses_rd = '1' and id_rd_idx(4) = '1') or
                                    (id_dec.uses_rs1 = '1' and id_rs1_idx(4) = '1') or
                                    (id_dec.uses_rs2 = '1' and id_rs2_idx(4) = '1'))) else
                   '0';
    id_wait_rs1 <= id_dec.uses_rs1 or id_dec.hold_rs1;
    -- Classes da instrução SYSTEM, com as mesmas equações que a unidade de trap usaria em EX a partir dos campos da
    -- instrução: a decodificação sai do estágio EX e entra no ID/EX já pronta
    sys_is_system <= '1' when eff_opcode = OPCODE_SYSTEM else '0';
    sys_is_csr    <= '1' when (sys_is_system = '1' and instr(14 downto 12) /= FUNCT3_PRIV and
                               instr(14 downto 12) /= FUNCT3_SYSTEM_RESERVED) else '0';
    sys_no_regs   <= '1' when (instr(14 downto 12) = FUNCT3_PRIV and id_rd_idx = REG_ZERO and
                               id_rs1_idx = REG_ZERO) else '0';
    sys_ecall     <= '1' when (sys_is_system = '1' and sys_no_regs = '1' and
                               instr(31 downto 20) = IMM12_ECALL) else '0';
    sys_ebreak    <= '1' when (sys_is_system = '1' and sys_no_regs = '1' and
                               instr(31 downto 20) = IMM12_EBREAK) else '0';
    sys_mret      <= '1' when (sys_is_system = '1' and sys_no_regs = '1' and instr(31 downto 20) = IMM12_MRET) else '0';
    sys_wfi       <= '1' when (sys_is_system = '1' and sys_no_regs = '1' and instr(31 downto 20) = IMM12_WFI) else '0';
    sys_illegal   <= '1' when (sys_is_system = '1' and sys_is_csr = '0' and sys_ecall = '0' and sys_ebreak = '0' and
                               sys_mret = '0' and sys_wfi = '0' and sys_mnret = '0') else '0';
    sys_mnret     <= '1' when (ISA_SMRNMI and sys_is_system = '1' and sys_no_regs = '1' and
                               instr(31 downto 20) = IMM12_MNRET) else '0';
    sys_fencei    <= '1' when (eff_opcode = OPCODE_MISC_MEM and instr(14 downto 12) = FUNCT3_FENCE_I) else '0';
    o_sysf        <= sys_mnret & sys_fencei & sys_illegal & sys_wfi & sys_mret & sys_ebreak & sys_ecall;

    -- A legalidade de SYSTEM é da trap_unit (o_sysf); o resto é ilegal quando ninguém reivindica.
    sys_opcode   <= '1' when id_opcode = OPCODE_SYSTEM else '0';
    o_illegal    <= ((not id_dec.claim) and (not sys_opcode)) or id_bad_reg;
    o_sel_pc_rs1 <= id_dec.sel_pc_rs1;

    inst_extender_imm : entity work.extender_imm
        port map (
            i_instr => instr(31 downto 7),
            i_op    => id_ext_imm_op,
            o_imm   => ext_imm
        );

    inst_forwarding_match : entity work.forwarding_match
        port map (
            i_rs1       => rf_rs1_idx,
            i_rs2       => rf_rs2_idx,
            i_ex_rd     => i_ex_rd,
            i_ex_we     => i_ex_we_reg,
            i_mem_rd    => i_mem_rd,
            i_mem_we    => i_mem_we_reg,
            i_wb_rd     => i_memwb_rd,
            i_wb_we     => i_memwb_we_reg,
            o_match_rs1 => id_match_rs1,
            o_match_rs2 => id_match_rs2
        );

    inst_forwarding_unit : entity work.forwarding_unit
        port map (
            i_match_rs1 => id_match_rs1,
            i_match_rs2 => id_match_rs2,
            o_fwd_rs1   => o_fwd_rs1,
            o_fwd_rs2   => o_fwd_rs2
        );

    eff_opcode <= id_dec.opcode;
    o_opcode   <= eff_opcode;
    o_alu_op   <= id_dec.op;
    o_alu_sel  <= alu_result_select(id_alu_sel_op);

    rf_rs1_idx <= id_rs1_idx(reg_st'range);
    rf_rs2_idx <= id_rs2_idx(reg_st'range);
    rf_rd_idx  <= i_wb_rd;

    inst_regfile : entity work.reg_file
        generic map (
            data_width => word_st'length,
            addr_width => reg_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => i_wb_we,
            i_rs1    => rf_rs1_idx,
            i_rs2    => rf_rs2_idx,
            i_rd     => rf_rd_idx,
            i_d      => i_wb_data,
            o_rs1    => rf_rs1_val,
            o_rs2    => o_rs2_val
        );

    inst_hdu : entity work.hazard_detection_unit
        port map (
            i_ifid_valid    => i_ifid_valid,
            i_ifid_rs1      => rf_rs1_idx,
            i_ifid_rs2      => rf_rs2_idx,
            i_ifid_uses_rs1 => id_wait_rs1,
            i_ifid_uses_rs2 => id_dec.uses_rs2,
            i_idex_rd       => i_ex_rd,
            i_idex_ld       => i_ex_ld,
            i_exmem_rd      => i_mem_rd,
            i_exmem_ld      => i_mem_ld,
            i_stall         => stall_in,
            o_pc_we         => hdu_pc_we,
            o_ifid_we       => hdu_ifid_we,
            o_bubble_sel    => id_bubble_sel
        );

    inst_bubble_mux : entity work.bubble_mux
        port map (
            i_sel     => id_hold_sel,
            i_we_reg  => id_dec.we_rd,
            i_we_dmem => cu_we_dmem,
            i_re_dmem => cu_re_dmem,
            i_en_dmem => cu_en_dmem,
            o_we_reg  => o_we_reg,
            o_we_dmem => o_we_dmem,
            o_re_dmem => o_re_dmem,
            o_en_dmem => o_en_dmem
        );

    o_idex_valid <= i_ifid_valid and (not id_hold_sel);

end architecture rtl;
