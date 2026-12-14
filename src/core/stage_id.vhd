-- =============================================================================
-- Estágio ID (Instruction Decode) do Pipeline RV32
--
-- Encapsula a decodificação de instruções, leitura/escrita no banco de
-- registradores e detecção de hazards no segundo estágio do pipeline:
--   1. Unidade de controle base RV32I (control_unit) e decodificadores opcionais
--      das extensões M (m_decode), Zicsr (csr_decode) e Zicond (zicond_decode).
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

entity stage_id is
    port (
        -- Sinal de clock principal do processador.
        i_clk           : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst           : in    std_logic;
        -- Bit de validade da instrução presente no registrador IF/ID.
        i_ifid_valid    : in    std_logic;
        -- Palavra de instrução de 32 bits presente no registrador IF/ID.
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
        o_ext_ram_op    : out   ext_ram_op_st;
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
        -- Indica que a instrução pertence à extensão M (multiplicação/divisão).
        o_is_muldiv     : out   std_logic;
        -- Indica que a instrução pertence à extensão Zicsr (acesso a registrador CSR).
        o_is_csr        : out   std_logic;
        -- Classes da instrução SYSTEM decodificadas em ID, para o estágio EX não decodificar: bit 0 ECALL, 1 EBREAK, 2 MRET,
        -- 3 WFI e 4 instrução SYSTEM ilegal.
        o_sysf          : out   std_logic_vector(5 downto 0);
        -- Habilitação de escrita na memória de dados (filtrada pelo bubble_mux).
        o_we_ram        : out   std_logic;
        -- Habilitação de leitura na memória de dados (filtrada pelo bubble_mux).
        o_re_ram        : out   std_logic;
        -- Habilitação geral da memória de dados (filtrada pelo bubble_mux).
        o_en_ram        : out   std_logic;
        -- Campo opcode (bits [6:0]) da instrução.
        o_opcode        : out   opcode_st;
        -- Campo funct3 (bits [14:12]) da instrução.
        o_funct3        : out   funct3_st;
        -- Instrução inexistente em RV32I e fora da extensão M ('1' = ilegal).
        o_illegal       : out   std_logic
    );
end entity stage_id;

architecture rtl of stage_id is

    -- Alias para o campo opcode (bits [6:0]) da instrução em IF/ID.
    alias id_opcode  : opcode_st is i_instr(6 downto 0);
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
    -- Indicador de instrução SYSTEM ilegal.
    signal sys_illegal   : std_logic;
    -- Alias para o campo do registrador destino rd (bits [11:7]), de 5 bits.
    alias id_rd_idx  : reg_field_st is i_instr(11 downto 7);
    -- Alias para o campo do registrador fonte rs1 (bits [19:15]), de 5 bits.
    alias id_rs1_idx : reg_field_st is i_instr(19 downto 15);
    -- Alias para o campo do registrador fonte rs2 (bits [24:20]), de 5 bits.
    alias id_rs2_idx : reg_field_st is i_instr(24 downto 20);

    -- Operação do extensor de imediato gerada pela unidade de controle base.
    signal   cu_ext_imm_op   : ext_imm_op_st;
    -- Código de operação da ULA gerado pela unidade de controle.
    signal   cu_alu_op       : alu_op_st;
    -- Código de operação da ULA efetivo, com a substituição feita pela extensão Zimop.
    signal   id_alu_op       : alu_op_st;
    -- Opcode gerado pela unidade de controle, antes da substituição feita pela extensão Zimop.
    signal   cu_opcode       : opcode_st;
    -- Indica uma dica (ntl.* ou pause) decodificada no estágio ID, que executa como nop.
    signal   id_is_hint      : std_logic;
    -- Indica uma dica ntl.* da extensão Zihintntl.
    signal   id_is_ntl       : std_logic;
    -- Indica a dica pause da extensão Zihintpause.
    signal   id_is_pause     : std_logic;
    -- Indica instrução da extensão Zimop (mop.r.n ou mop.rr.n) decodificada no estágio ID.
    signal   id_is_zimop     : std_logic;
    -- Habilitação de escrita em registrador do decodificador Zimop.
    signal   zimop_we_reg    : std_logic;
    -- Operação da ULA sem resultado de dados do decodificador Zimop.
    signal   zimop_alu_op    : alu_op_st;
    -- Opcode que o decodificador Zimop apresenta aos estágios seguintes.
    signal   zimop_opcode    : opcode_st;
    -- Operação efetiva do extensor de imediato (forçada para EXT_IMM_I em instruções SYSTEM/CSR).
    signal   id_ext_imm_op   : ext_imm_op_st;
    -- Habilitação de escrita em registrador da unidade de controle base RV32I.
    signal   base_we_reg     : std_logic;
    -- Habilitação de escrita em registrador do decodificador da extensão M.
    signal   m_we_reg        : std_logic;
    -- Habilitação de escrita em registrador do decodificador Zicsr.
    signal   csr_we_reg      : std_logic;
    -- Habilitação de escrita em registrador do decodificador Zicond.
    signal   zc_we_reg       : std_logic;
    -- Habilitação de escrita em registrador combinada antes do bubble_mux.
    signal   cu_we_reg       : std_logic;
    -- Seletor PC/rs1 da unidade de controle base RV32I.
    signal   base_sel_pc_rs1 : std_logic;
    -- Seletor PC/rs1 do decodificador da extensão M.
    signal   m_sel_pc_rs1    : std_logic;
    -- Seletor PC/rs1 do decodificador da extensão Zicond.
    signal   zc_sel_pc_rs1   : std_logic;
    -- Código de operação entregue ao estágio EX pelo decodificador da extensão Zicond.
    signal   zc_alu_op       : alu_op_st;
    -- Indica instrução da extensão Zicond decodificada no estágio ID.
    signal   id_is_zicond    : std_logic;
    -- Indica uso de imediato I-type solicitado por csr_decode.
    signal   csr_use_imm_i   : std_logic;
    -- Habilitação de escrita na memória de dados antes do bubble_mux.
    signal   cu_we_ram       : std_logic;
    -- Habilitação de leitura na memória de dados antes do bubble_mux.
    signal   cu_re_ram       : std_logic;
    -- Casamentos de rs1 com as instruções à frente.
    signal   id_match_rs1    : fwd_match_st;
    -- Casamentos de rs2 com as instruções à frente.
    signal   id_match_rs2    : fwd_match_st;
    -- Índice do registrador rs1 no banco de registradores: os reg_st'length bits baixos do campo da instrução.
    signal   rf_rs1_idx      : reg_st;
    -- Índice do registrador rs2 no banco de registradores.
    signal   rf_rs2_idx      : reg_st;
    -- Índice do registrador rd de escrita no banco de registradores.
    signal   rf_rd_idx       : reg_st;

    -- Habilitação geral da memória de dados antes do bubble_mux.
    signal cu_en_ram     : std_logic;
    -- Seletor de inserção de bolha gerado pela HDU.
    signal id_bubble_sel : std_logic;
    -- Instrução ilegal segundo o control_unit, antes de a extensão M reivindicá-la.
    signal cu_illegal    : std_logic;
    -- Indica instrução da extensão M decodificada no estágio ID.
    signal id_is_muldiv  : std_logic;
    -- Indica FENCE.I decodificado no estágio ID e legal porque a extensão Zifencei existe.
    signal id_is_fencei  : std_logic;
    -- Indica instrução que usa, como rd, rs1 ou rs2, um registrador x16 a x31 que o RV32E não tem.
    signal id_bad_reg    : std_logic;
    -- Indica que o campo rd da instrução é um registrador de destino de fato.
    signal id_uses_rd    : std_logic;
    -- Indica que o campo rs1 da instrução é um registrador de origem de fato.
    signal id_uses_rs1   : std_logic;
    -- Indica que o campo rs2 da instrução é um registrador de origem de fato.
    signal id_uses_rs2   : std_logic;

begin

    o_rs1_idx <= id_rs1_idx;
    o_rs2_idx <= id_rs2_idx;
    o_rd_idx  <= id_rd_idx;

    inst_control_unit : entity work.control_unit
        port map (
            i_inst        => i_instr,
            o_sel_pc4_alu => o_sel_pc4_alu,
            o_ext_imm_op  => cu_ext_imm_op,
            o_wb_sel      => o_wb_sel,
            o_we_reg      => base_we_reg,
            o_ext_ram_op  => o_ext_ram_op,
            o_sel_rs2_imm => o_sel_rs2_imm,
            o_sel_pc_rs1  => base_sel_pc_rs1,
            o_alu_op      => cu_alu_op,
            o_we_ram      => cu_we_ram,
            o_re_ram      => cu_re_ram,
            o_en_ram      => cu_en_ram,
            o_opcode      => cu_opcode,
            o_funct3      => o_funct3,
            o_illegal     => cu_illegal
        );

    gen_m_decode : if ISA_ZMMUL generate

        inst_m_decode : entity work.m_decode
            port map (
                i_instr      => i_instr,
                o_is_muldiv  => id_is_muldiv,
                o_we_reg     => m_we_reg,
                o_sel_pc_rs1 => m_sel_pc_rs1
            );

    else generate
        id_is_muldiv <= '0';
        m_we_reg     <= '0';
        m_sel_pc_rs1 <= '0';
    end generate gen_m_decode;

    gen_zicond_decode : if ISA_ZICOND generate

        inst_zicond_decode : entity work.zicond_decode
            port map (
                i_instr      => i_instr,
                o_is_zicond  => id_is_zicond,
                o_alu_op     => zc_alu_op,
                o_we_reg     => zc_we_reg,
                o_sel_pc_rs1 => zc_sel_pc_rs1
            );

    else generate
        id_is_zicond  <= '0';
        zc_alu_op     <= (others => '0');
        zc_we_reg     <= '0';
        zc_sel_pc_rs1 <= '0';
    end generate gen_zicond_decode;

    gen_zimop_decode : if ISA_ZIMOP generate

        inst_zimop_decode : entity work.zimop_decode
            port map (
                i_instr    => i_instr,
                o_is_zimop => id_is_zimop,
                o_we_reg   => zimop_we_reg,
                o_alu_op   => zimop_alu_op,
                o_opcode   => zimop_opcode
            );

    else generate
        id_is_zimop  <= '0';
        zimop_we_reg <= '0';
        zimop_alu_op <= ALU_ADD;
        zimop_opcode <= OPCODE_OP_IMM;
    end generate gen_zimop_decode;

    gen_zihintntl_decode : if ISA_ZIHINTNTL generate

        inst_zihintntl_decode : entity work.zihintntl_decode
            port map (
                i_instr   => i_instr,
                o_is_hint => id_is_ntl
            );

    else generate
        id_is_ntl <= '0';
    end generate gen_zihintntl_decode;

    gen_zihintpause_decode : if ISA_ZIHINTPAUSE generate

        inst_zihintpause_decode : entity work.zihintpause_decode
            port map (
                i_instr   => i_instr,
                o_is_hint => id_is_pause
            );

    else generate
        id_is_pause <= '0';
    end generate gen_zihintpause_decode;

    id_is_hint <= id_is_ntl or id_is_pause;

    gen_csr_decode : if ISA_ZICSR generate

        inst_csr_decode : entity work.csr_decode
            port map (
                i_instr     => i_instr,
                o_is_csr    => o_is_csr,
                o_we_reg    => csr_we_reg,
                o_use_imm_i => csr_use_imm_i
            );

    else generate
        -- Sem CSRs, SYSTEM ainda carrega o imediato tipo I: o detector de exceções distingue ECALL de EBREAK por ele.
        csr_use_imm_i <= '1' when i_instr(6 downto 0) = OPCODE_SYSTEM else '0';
        o_is_csr      <= '0';
        csr_we_reg    <= '0';
    end generate gen_csr_decode;

    o_is_muldiv   <= id_is_muldiv;
    id_is_fencei  <= '1' when (ISA_ZIFENCEI and id_opcode = OPCODE_MISC_MEM and
                                  i_instr(14 downto 12) = FUNCT3_FENCE_I) else
                     '0';
    -- No RV32E o bit mais alto de cada campo de registrador usado precisa ser zero.
    id_uses_rd    <= '1' when (id_opcode = OPCODE_LUI or id_opcode = OPCODE_AUIPC or id_opcode = OPCODE_JAL or
                                  id_opcode = OPCODE_JALR or id_opcode = OPCODE_LOAD or id_opcode = OPCODE_OP_IMM or
                                  id_opcode = OPCODE_OP or
                                  (id_opcode = OPCODE_SYSTEM and i_instr(14 downto 12) /= FUNCT3_PRIV)) else
                     '0';
    id_uses_rs1   <= '1' when (id_opcode = OPCODE_JALR or id_opcode = OPCODE_BRANCH or id_opcode = OPCODE_LOAD or
                                  id_opcode = OPCODE_STORE or id_opcode = OPCODE_OP_IMM or id_opcode = OPCODE_OP or
                                  (id_opcode = OPCODE_SYSTEM and i_instr(14) = '0' and
                                      i_instr(14 downto 12) /= FUNCT3_PRIV)) else
                     '0';
    id_uses_rs2   <= '1' when (id_opcode = OPCODE_BRANCH or id_opcode = OPCODE_STORE or id_opcode = OPCODE_OP) else
                     '0';
    id_bad_reg    <= '1' when (RVE and
                                  ((id_uses_rd = '1' and id_rd_idx(4) = '1') or
                                      (id_uses_rs1 = '1' and id_rs1_idx(4) = '1') or
                                      (id_uses_rs2 = '1' and id_rs2_idx(4) = '1'))) else
                     '0';
    -- Classes da instrução SYSTEM, com as mesmas equações que a unidade de trap usaria em EX a partir dos campos da
    -- instrução: a decodificação sai do estágio EX e entra no ID/EX já pronta
    sys_is_system <= '1' when eff_opcode = OPCODE_SYSTEM else '0';
    sys_is_csr    <= '1' when (sys_is_system = '1' and i_instr(14 downto 12) /= FUNCT3_PRIV and
                               i_instr(14 downto 12) /= FUNCT3_SYSTEM_RESERVED) else '0';
    sys_no_regs   <= '1' when (i_instr(14 downto 12) = FUNCT3_PRIV and id_rd_idx = REG_ZERO and
                               id_rs1_idx = REG_ZERO) else '0';
    sys_ecall     <= '1' when (sys_is_system = '1' and sys_no_regs = '1' and i_instr(31 downto 20) = IMM12_ECALL) else '0';
    sys_ebreak    <= '1' when (sys_is_system = '1' and sys_no_regs = '1' and i_instr(31 downto 20) = IMM12_EBREAK) else '0';
    sys_mret      <= '1' when (sys_is_system = '1' and sys_no_regs = '1' and i_instr(31 downto 20) = IMM12_MRET) else '0';
    sys_wfi       <= '1' when (sys_is_system = '1' and sys_no_regs = '1' and i_instr(31 downto 20) = IMM12_WFI) else '0';
    sys_illegal   <= '1' when (sys_is_system = '1' and sys_is_csr = '0' and sys_ecall = '0' and sys_ebreak = '0' and
                               sys_mret = '0' and sys_wfi = '0') else '0';
    sys_fencei    <= '1' when (eff_opcode = OPCODE_MISC_MEM and i_instr(14 downto 12) = FUNCT3_FENCE_I) else '0';
    o_sysf        <= sys_fencei & sys_illegal & sys_wfi & sys_mret & sys_ebreak & sys_ecall;

    o_illegal     <= (cu_illegal and (not id_is_muldiv) and (not id_is_fencei) and (not id_is_zicond)) or id_bad_reg;
    cu_we_reg     <= (base_we_reg or m_we_reg or csr_we_reg or zimop_we_reg or zc_we_reg) and (not id_is_hint);
    o_sel_pc_rs1  <= base_sel_pc_rs1 or m_sel_pc_rs1 or zc_sel_pc_rs1;
    id_ext_imm_op <= EXT_IMM_I when csr_use_imm_i = '1' else cu_ext_imm_op;

    inst_extender_imm : entity work.extender_imm
        port map (
            i_instr => i_instr(31 downto 7),
            i_op    => id_ext_imm_op,
            o_imm   => o_imm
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

    id_alu_op <= zimop_alu_op when id_is_zimop = '1' else cu_alu_op;
    eff_opcode <= zimop_opcode when id_is_zimop = '1' else cu_opcode;
    o_opcode   <= eff_opcode;
    o_alu_op  <= zc_alu_op when id_is_zicond = '1' else id_alu_op;
    o_alu_sel <= alu_result_select(id_alu_op);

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
            o_rs1    => o_rs1_val,
            o_rs2    => o_rs2_val
        );

    inst_hdu : entity work.hazard_detection_unit
        port map (
            i_ifid_valid   => i_ifid_valid,
            i_ifid_rs1     => rf_rs1_idx,
            i_ifid_rs2     => rf_rs2_idx,
            i_ifid_opcode  => id_opcode,
            i_idex_rd      => i_ex_rd,
            i_idex_ld      => i_ex_ld,
            i_exmem_rd     => i_mem_rd,
            i_exmem_ld     => i_mem_ld,
            i_stall        => i_pipe_stall,
            o_pc_we        => o_pc_we,
            o_ifid_we      => o_ifid_we,
            o_bubble_sel   => id_bubble_sel
        );

    inst_bubble_mux : entity work.bubble_mux
        port map (
            i_sel    => id_bubble_sel,
            i_we_reg => cu_we_reg,
            i_we_ram => cu_we_ram,
            i_re_ram => cu_re_ram,
            i_en_ram => cu_en_ram,
            o_we_reg => o_we_reg,
            o_we_ram => o_we_ram,
            o_re_ram => o_re_ram,
            o_en_ram => o_en_ram
        );

    o_idex_valid <= i_ifid_valid and (not id_bubble_sel);

end architecture rtl;
