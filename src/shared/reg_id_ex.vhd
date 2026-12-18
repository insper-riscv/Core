-- =============================================================================
-- Registrador de estágio ID/EX do pipeline RV32IM de 5 estágios
--
-- Captura, na borda de subida de i_clk, os operandos lidos do banco de
-- registradores, o imediato estendido, os endereços de registradores e os
-- sinais de controle decodificados no estágio ID, disponibilizando-os ao
-- estágio EX no ciclo seguinte.
--
-- Prioridade dos controles síncronos:
--   1. i_rst = '1' ou i_flush = '1' -> zera os sinais de controle e marca o pacote
--                                      como bolha (o_valid = '0'); os campos de
--                                      dados (PC, PC + 4, operandos, imediato e
--                                      seletores de adiantamento) não são
--                                      limpos.
--   2. i_en = '1'                   -> captura as entradas normalmente.
--   3. i_en = '0'                   -> mantém o estado atual (stall).
--
-- Só os bits de controle têm limpeza síncrona, de modo que o flush de desvio e de
-- trap, que nasce no laço do estágio EX, alimenta cerca de 40 registradores em
-- vez de 200. Os campos de dados, entre eles as cópias do seletor de adiantamento,
-- só têm habilitação: o valor de uma bolha nunca produz efeito, porque o_valid e
-- os habilitadores de escrita (zerados) travam todo uso dele.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.fwd_consts.all;
use work.decode_pkg.all;

entity reg_id_ex is
    generic (
        -- Número de cópias registradas do seletor de adiantamento de cada operando.
        fwd_copies : positive := FWD_COPIES
    );
    port (
        -- Sinal de clock.
        i_clk           : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst           : in    std_logic;
        -- Habilita a atualização do registrador ID/EX ('1' = avança, '0' = congela).
        i_en            : in    std_logic;
        -- Limpa o registrador injetando bolha ('1' = flush por desvio/trap).
        i_flush         : in    std_logic;
        -- Validade da instrução vinda do estágio ID.
        i_valid         : in    std_logic;
        -- Endereço PC da instrução no estágio ID.
        i_pc            : in    word_st;
        -- Valor de PC + 4 da instrução no estágio ID.
        i_pc4           : in    word_st;
        -- Endereço do registrador fonte rs1.
        i_rs1           : in    reg_field_st;
        -- Endereço do registrador destino rd.
        i_rd            : in    reg_field_st;
        -- Valor lido da porta rs1 do banco de registradores.
        i_rs1_val       : in    word_st;
        -- Valor lido da porta rs2 do banco de registradores.
        i_rs2_val       : in    word_st;
        -- Imediato de 32 bits estendido no estágio ID.
        i_imm           : in    word_st;
        -- Indica salto incondicional (JAL / JALR) vindo da unidade de controle.
        i_sel_pc4_alu   : in    std_logic;
        -- Seletor da fonte de escrita no estágio WB.
        i_wb_sel        : in    wb_sel_st;
        -- Habilita escrita no banco de registradores (pós-bubble_mux).
        i_we_reg        : in    std_logic;
        -- Modo de extensão de leitura da memória de dados.
        i_ext_dmem_op    : in    ext_dmem_op_st;
        -- Seleciona o operando B da ULA ('0' = rs2, '1' = imediato).
        i_sel_rs2_imm   : in    std_logic;
        -- Seleciona o operando A da ULA ('0' = PC, '1' = rs1).
        i_sel_pc_rs1    : in    std_logic;
        -- Código de operação da ULA.
        i_alu_op        : in    alu_op_st;
        -- Seleção one-hot do resultado da ULA, decodificada no estágio ID.
        i_alu_sel       : in    alu_sel_st;
        -- Seletor do adiantamento de rs1, calculado no estágio ID (forwarding_match e forwarding_unit).
        i_fwd_rs1       : in    fwd_sel_st;
        -- Seletor do adiantamento de rs2, calculado no estágio ID.
        i_fwd_rs2       : in    fwd_sel_st;
        -- Unidade que executa a instrução, um bit por unidade.
        i_unit          : in    unit_st := UNIT_NONE;
        -- Classes SYSTEM decodificadas em ID (ECALL, EBREAK, MRET, WFI, SYSTEM ilegal, FENCE.I e MNRET).
        i_sysf          : in    std_logic_vector(6 downto 0) := (others => '0');
        -- Micro-operação de uma instrução do Zcmp (bit 1) e há outras depois dela (bit 0).
        i_seq           : in    std_logic_vector(1 downto 0) := (others => '0');
        -- Salto por tabela do Zcmt (bit 0) com a busca da entrada em falha (bit 1).
        i_tbl           : in    std_logic_vector(1 downto 0) := (others => '0');
        -- A PMP negou a busca da instrução em ID: a palavra do PC (bit 0) ou a seguinte (bit 1).
        i_fetch_denied  : in    std_logic_vector(1 downto 0) := "00";
        -- Indica instrução inexistente (gera exceção de instrução ilegal no estágio EX).
        i_illegal       : in    std_logic := '0';
        -- Habilita escrita na memória de dados (pós-bubble_mux).
        i_we_dmem        : in    std_logic;
        -- Habilita leitura da memória de dados (pós-bubble_mux).
        i_re_dmem        : in    std_logic;
        -- Habilita acesso à memória de dados (pós-bubble_mux).
        i_en_dmem        : in    std_logic;
        -- Campo opcode da instrução.
        i_opcode        : in    opcode_st;
        -- Campo funct3 da instrução.
        i_funct3        : in    funct3_st;
        -- Validade da instrução registrada no estágio EX.
        o_valid         : out   std_logic;
        -- Endereço PC registrado para o estágio EX.
        o_pc            : out   word_st;
        -- Valor de PC + 4 registrado para o estágio EX.
        o_pc4           : out   word_st;
        -- Endereço de rs1 registrado para o estágio EX (usado pela Forwarding Unit).
        o_rs1           : out   reg_field_st;
        -- Endereço de rd registrado para o estágio EX (usado pela HDU e estágios seguintes).
        o_rd            : out   reg_field_st;
        -- Valor de rs1 registrado para o estágio EX.
        o_rs1_val       : out   word_st;
        -- Valor de rs2 registrado para o estágio EX.
        o_rs2_val       : out   word_st;
        -- Imediato estendido registrado para o estágio EX.
        o_imm           : out   word_st;
        -- Sinal de salto incondicional registrado para o estágio EX.
        o_sel_pc4_alu   : out   std_logic;
        -- Seletor de write-back registrado para o estágio EX.
        o_wb_sel        : out   wb_sel_st;
        -- Habilitação de escrita no banco de registradores registrada para o estágio EX.
        o_we_reg        : out   std_logic;
        -- Modo de extensão de leitura da memória de dados registrado para o estágio EX.
        o_ext_dmem_op    : out   ext_dmem_op_st;
        -- Seletor do operando B da ULA registrado para o estágio EX.
        o_sel_rs2_imm   : out   std_logic;
        -- Seletor do operando A da ULA registrado para o estágio EX.
        o_sel_pc_rs1    : out   std_logic;
        -- Código de operação da ULA registrado para o estágio EX.
        o_alu_op        : out   alu_op_st;
        -- Seleção one-hot do resultado da ULA registrada para o estágio EX.
        o_alu_sel       : out   alu_sel_st;
        -- Cópias do seletor de adiantamento de rs1 registrado, a cópia i nos bits (2i + 1 downto 2i).
        o_fwd_rs1       : out   std_logic_vector((2 * fwd_copies) - 1 downto 0);
        -- Cópias do seletor de adiantamento de rs2 registrado, a cópia i nos bits (2i + 1 downto 2i).
        o_fwd_rs2       : out   std_logic_vector((2 * fwd_copies) - 1 downto 0);
        -- Unidade registrada para o estágio EX.
        o_unit          : out   unit_st;
        -- Classes SYSTEM registradas.
        o_sysf          : out   std_logic_vector(6 downto 0);
        -- Micro-operação de uma instrução do Zcmp (bit 1) e há outras depois dela (bit 0), registrado.
        o_seq           : out   std_logic_vector(1 downto 0);
        -- Salto por tabela do Zcmt (bit 0) com a busca da entrada em falha (bit 1), registrado.
        o_tbl           : out   std_logic_vector(1 downto 0);
        -- A PMP negou a busca da instrução em EX.
        o_fetch_denied  : out   std_logic_vector(1 downto 0);
        -- Indica instrução ilegal registrada em ID/EX.
        o_illegal       : out   std_logic;
        -- Habilitação de escrita na memória de dados registrada para o estágio EX.
        o_we_dmem        : out   std_logic;
        -- Habilitação de leitura da memória de dados registrada para o estágio EX.
        o_re_dmem        : out   std_logic;
        -- A instrução em EX é um load com rd diferente de x0 (para a detecção load-use em ID).
        o_ld            : out   std_logic;
        -- Habilitação de acesso à memória de dados registrada para o estágio EX.
        o_en_dmem        : out   std_logic;
        -- Campo opcode registrado para o estágio EX.
        o_opcode        : out   opcode_st;
        -- Campo funct3 registrado para o estágio EX.
        o_funct3        : out   funct3_st
    );
end entity reg_id_ex;

architecture rtl of reg_id_ex is

    -- Atributo do Quartus que mantém registradores replicados em vez de fundi-los.
    attribute preserve : boolean;

    -- Bit de validade armazenado no registrador ID/EX.
    signal r_valid         : std_logic    := '0';
    -- Endereço PC armazenado.
    signal r_pc            : word_st       := (others => '0');
    -- Valor de PC + 4 armazenado.
    signal r_pc4           : word_st       := (others => '0');
    -- Endereço de rs1 armazenado.
    signal r_rs1           : reg_field_st  := (others => '0');
    -- Endereço de rd armazenado.
    signal r_rd            : reg_field_st  := (others => '0');
    -- Valor de rs1 armazenado.
    signal r_rs1_val       : word_st       := (others => '0');
    -- Valor de rs2 armazenado.
    signal r_rs2_val       : word_st       := (others => '0');
    -- Imediato estendido armazenado.
    signal r_imm           : word_st       := (others => '0');
    -- Sinal de salto incondicional armazenado.
    signal r_sel_pc4_alu   : std_logic    := '0';
    -- Seletor de write-back armazenado.
    signal r_wb_sel        : wb_sel_st     := (others => '0');
    -- Habilitação de escrita em registrador armazenada.
    signal r_we_reg        : std_logic    := '0';
    -- Modo de extensão da memória de dados armazenado.
    signal r_ext_dmem_op    : ext_dmem_op_st := (others => '0');
    -- Seletor de operando B da ULA armazenado.
    signal r_sel_rs2_imm   : std_logic    := '0';
    -- Seletor de operando A da ULA armazenado.
    signal r_sel_pc_rs1    : std_logic    := '0';
    -- Código de operação da ULA armazenado.
    signal r_alu_op        : alu_op_st     := (others => '0');
    -- Seleção one-hot do resultado da ULA armazenada.
    signal r_alu_sel       : alu_sel_st    := (others => '0');
    -- Cópias do seletor de adiantamento de rs1 armazenadas; o Quartus não as funde (preserve).
    signal r_fwd_rs1       : std_logic_vector((2 * fwd_copies) - 1 downto 0) := (others => '0');
    -- Cópias do seletor de adiantamento de rs2 armazenadas; o Quartus não as funde (preserve).
    signal r_fwd_rs2       : std_logic_vector((2 * fwd_copies) - 1 downto 0) := (others => '0');
    -- Unidade armazenada.
    signal r_unit          : unit_st       := UNIT_NONE;
    -- Indica instrução ilegal registrada.
    signal r_illegal       : std_logic    := '0';
    -- Habilitação de escrita na memória de dados armazenada.
    signal r_we_dmem        : std_logic    := '0';
    -- Habilitação de leitura da memória de dados armazenada.
    signal r_re_dmem        : std_logic    := '0';
    -- Load com rd diferente de x0 armazenado.
    signal r_ld            : std_logic    := '0';
    -- Entrada: o registrador destino é diferente de x0.
    signal in_rd_nz        : std_logic;
    -- Habilitação de acesso à memória de dados armazenada.
    signal r_en_dmem        : std_logic    := '0';
    -- Campo opcode armazenado.
    signal r_opcode        : opcode_st     := (others => '0');
    -- Classes SYSTEM armazenadas (o_sysf de ID).
    signal r_sysf          : std_logic_vector(6 downto 0) := (others => '0');
    -- Marcas da micro-operação do Zcmp armazenadas (o_seq de ID).
    signal r_seq           : std_logic_vector(1 downto 0) := (others => '0');
    -- Marcas do salto por tabela do Zcmt armazenadas (o_tbl de ID).
    signal r_tbl           : std_logic_vector(1 downto 0) := (others => '0');
    -- A PMP negou a busca da instrução armazenada.
    signal r_fetch_denied  : std_logic_vector(1 downto 0) := "00";
    -- Campo funct3 armazenado.
    signal r_funct3        : funct3_st     := (others => '0');

    -- As cópias do seletor de adiantamento ficam como registradores distintos, um por fatia do multiplexador.
    attribute preserve of r_fwd_rs1 : signal is true;
    attribute preserve of r_fwd_rs2 : signal is true;

begin

    in_rd_nz <= '1' when i_rd(reg_st'range) /= REG_IDX_ZERO else '0';

    proc_reg_id_ex_ctrl_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_flush = '1' then
                r_valid         <= '0';
                r_rs1           <= (others => '0');
                r_rd            <= (others => '0');
                r_sel_pc4_alu   <= '0';
                r_wb_sel        <= (others => '0');
                r_we_reg        <= '0';
                r_ext_dmem_op    <= (others => '0');
                r_sel_rs2_imm   <= '0';
                r_sel_pc_rs1    <= '0';
                r_alu_op        <= (others => '0');
                r_alu_sel       <= (others => '0');
                r_unit          <= UNIT_NONE;
                r_sysf          <= (others => '0');
                r_seq           <= (others => '0');
                r_tbl           <= (others => '0');
                r_fetch_denied  <= "00";
                r_illegal       <= '0';
                r_we_dmem        <= '0';
                r_re_dmem        <= '0';
                r_ld            <= '0';
                r_en_dmem        <= '0';
                r_opcode        <= (others => '0');
                r_funct3        <= (others => '0');
            elsif i_en = '1' then
                r_valid         <= i_valid;
                r_rs1           <= i_rs1;
                r_rd            <= i_rd;
                r_sel_pc4_alu   <= i_sel_pc4_alu;
                r_wb_sel        <= i_wb_sel;
                r_we_reg        <= i_we_reg;
                r_ext_dmem_op    <= i_ext_dmem_op;
                r_sel_rs2_imm   <= i_sel_rs2_imm;
                r_sel_pc_rs1    <= i_sel_pc_rs1;
                r_alu_op        <= i_alu_op;
                r_alu_sel       <= i_alu_sel;
                r_unit          <= i_unit;
                r_sysf          <= i_sysf;
                r_seq           <= i_seq;
                r_tbl           <= i_tbl;
                r_fetch_denied  <= i_fetch_denied;
                r_illegal       <= i_illegal;
                r_we_dmem        <= i_we_dmem;
                r_re_dmem        <= i_re_dmem;
                r_ld            <= i_re_dmem and in_rd_nz;
                r_en_dmem        <= i_en_dmem;
                r_opcode        <= i_opcode;
                r_funct3        <= i_funct3;
            end if;
        end if;

    end process proc_reg_id_ex_ctrl_proc;

    proc_reg_id_ex_data_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_en = '1' then
                r_pc      <= i_pc;
                r_pc4     <= i_pc4;
                r_rs1_val <= i_rs1_val;
                r_rs2_val <= i_rs2_val;
                r_imm     <= i_imm;
                r_fwd_rs1 <= replicate(i_fwd_rs1, fwd_copies);
                r_fwd_rs2 <= replicate(i_fwd_rs2, fwd_copies);
            end if;
        end if;

    end process proc_reg_id_ex_data_proc;

    o_valid         <= r_valid;
    o_pc            <= r_pc;
    o_pc4           <= r_pc4;
    o_rs1           <= r_rs1;
    o_rd            <= r_rd;
    o_rs1_val       <= r_rs1_val;
    o_rs2_val       <= r_rs2_val;
    o_imm           <= r_imm;
    o_sel_pc4_alu   <= r_sel_pc4_alu;
    o_wb_sel        <= r_wb_sel;
    o_we_reg        <= r_we_reg;
    o_ext_dmem_op    <= r_ext_dmem_op;
    o_sel_rs2_imm   <= r_sel_rs2_imm;
    o_sel_pc_rs1    <= r_sel_pc_rs1;
    o_alu_op        <= r_alu_op;
    o_alu_sel       <= r_alu_sel;
    o_fwd_rs1       <= r_fwd_rs1;
    o_fwd_rs2       <= r_fwd_rs2;
    o_unit          <= r_unit;
    o_sysf          <= r_sysf;
    o_seq           <= r_seq;
    o_tbl           <= r_tbl;
    o_fetch_denied  <= r_fetch_denied;
    o_illegal       <= r_illegal;
    o_we_dmem        <= r_we_dmem;
    o_re_dmem        <= r_re_dmem;
    o_ld            <= r_ld;
    o_en_dmem        <= r_en_dmem;
    o_opcode        <= r_opcode;
    o_funct3        <= r_funct3;

end architecture rtl;
