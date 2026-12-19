-- =============================================================================
-- Montagem do registro de retirada (trace_retire)
--
-- Monta, de forma combinacional, o registro RVFI (trace_t) da instrução que está em WB, a partir dos dados que o
-- trace_pipe leva até lá e do write-back que o estágio WB faz no banco de registradores.
--   1. Retirada (i_retired): todos os campos, com as regras de zerar o que a instrução não usa.
--   2. Exceção (i_trap): trap em '1' e valid em '0', só com insn, pc_rdata, pc_wdata, intr, mode e ixl.
--   3. Sem instrução: TRACE_NONE.
-- Um acesso à memória que fica dentro de uma palavra tem a máscara e o dado alinhados à palavra que contém
-- mem_addr. Um acesso que cruza a palavra (Zicclsm) sai num registro só, com a máscara e o dado relativos a
-- mem_addr: o bit 0 da máscara é o byte de mem_addr.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.byte_mask_consts.all;
use work.trace_pkg.all;

entity trace_retire is
    port (
        -- Dados da instrução em WB, levados de ID até ali.
        i_wb      : in    trace_wb_t;
        -- '1' no primeiro ciclo de uma instrução válida em WB, a retirada dela.
        i_retired : in    std_logic;
        -- '1' no ciclo em que os dados em i_wb são de uma instrução que gerou uma exceção.
        i_trap    : in    std_logic;
        -- Habilitação de escrita do estágio WB no banco de registradores.
        i_rd_we   : in    std_logic;
        -- Índice do registrador que o estágio WB escreve.
        i_rd_idx  : in    reg_st;
        -- Dado que o estágio WB escreve, já estendido no caso de um load.
        i_rd_data : in    word_st;
        -- Registro da instrução retirada ou com exceção neste ciclo.
        o_trace   : out   trace_t
    );
end entity trace_retire;

architecture rtl of trace_retire is

    -- Instrução de 32 bits equivalente à do registro.
    signal full : word_st;
    -- Campo opcode da instrução.
    signal opcode : opcode_st;
    -- Campo funct3 da instrução.
    signal funct3 : funct3_st;
    -- A instrução é um load.
    signal is_load : std_logic;
    -- A instrução é um store.
    signal is_store : std_logic;
    -- A instrução é um acesso a CSR com o fonte num registrador.
    signal is_csr_reg : std_logic;
    -- A instrução lê o registrador do campo rs1.
    signal reads_rs1 : std_logic;
    -- A instrução lê o registrador do campo rs2.
    signal reads_rs2 : std_logic;
    -- O estágio WB escreve um registrador diferente de x0.
    signal writes_rd : std_logic;
    -- Posição do endereço efetivo dentro da palavra.
    signal offset : byte_offset_st;
    -- Máscara do tamanho do acesso, a partir do byte 0.
    signal size_mask : byte_mask_st;
    -- A máscara do tamanho expandida para os bits da palavra.
    signal size_bits : word_st;
    -- O acesso cruza o limite da palavra.
    signal crosses : std_logic;
    -- Máscara do tamanho deslocada para a posição do endereço na palavra.
    signal lane_mask : byte_mask_st;
    -- Valor carregado, sem a extensão de sinal ou de zero.
    signal load_value : word_st;
    -- Valor carregado na posição do endereço na palavra.
    signal load_lanes : word_st;

begin

    -- A classe da instrução (load, store, registradores lidos) sai da instrução de 32 bits equivalente; o campo insn do
    -- registro continua sendo a instrução como foi buscada.
    gen_c : if ISA_ZCA generate

        inst_zc_decompressor : entity work.zc_decompressor
            port map (
                i_instr      => i_wb.insn,
                o_instr      => full,
                o_compressed => open
            );

    else generate
        full <= i_wb.insn;
    end generate gen_c;

    opcode <= full(6 downto 0);
    funct3 <= full(14 downto 12);

    is_load    <= '1' when opcode = OPCODE_LOAD else '0';
    is_store   <= '1' when opcode = OPCODE_STORE else '0';
    is_csr_reg <= '1' when (opcode = OPCODE_SYSTEM and funct3(2) = '0' and funct3 /= FUNCT3_PRIV) else '0';

    reads_rs2 <= '1' when (opcode = OPCODE_OP or opcode = OPCODE_BRANCH or is_store = '1') else '0';
    reads_rs1 <= '1' when (reads_rs2 = '1' or opcode = OPCODE_OP_IMM or opcode = OPCODE_JALR or
                              is_load = '1' or is_csr_reg = '1') else
                 '0';
    writes_rd <= '1' when (i_rd_we = '1' and i_rd_idx /= REG_IDX_ZERO) else '0';

    offset <= i_wb.mem_addr(1 downto 0);

    -- Os dois bits baixos do funct3 de load e de store dão o tamanho: byte, meia palavra ou palavra.
    with funct3(1 downto 0) select size_mask <=
        BYTE_MASK_BYTE_0 when "00",
        BYTE_MASK_HALF_LOW when "01",
        BYTE_MASK_WORD when others;

    gen_lanes : for i in byte_mask_st'range generate
        size_bits(((i + 1) * BYTE_WIDTH) - 1 downto i * BYTE_WIDTH) <= (others => size_mask(i));
    end generate gen_lanes;

    crosses <= '1' when ((size_mask = BYTE_MASK_WORD and offset /= BYTE_OFFSET_0) or
                            (size_mask = BYTE_MASK_HALF_LOW and offset = BYTE_OFFSET_3)) else
               '0';

    with offset select lane_mask <=
        size_mask when BYTE_OFFSET_0,
        size_mask(2 downto 0) & "0" when BYTE_OFFSET_1,
        size_mask(1 downto 0) & "00" when BYTE_OFFSET_2,
        size_mask(0) & "000" when others;

    load_value <= i_rd_data and size_bits;

    with offset select load_lanes <=
        load_value when BYTE_OFFSET_0,
        load_value(23 downto 0) & x"00" when BYTE_OFFSET_1,
        load_value(15 downto 0) & x"0000" when BYTE_OFFSET_2,
        load_value(7 downto 0) & x"000000" when others;

    proc_record : process (all) is

        -- Registro em montagem.
        variable rec : trace_t;

    begin

        rec := TRACE_NONE;

        if i_retired = '1' or i_trap = '1' then
            rec.insn     := i_wb.insn;
            rec.trap     := i_trap;
            rec.intr     := i_wb.intr;
            rec.mode     := i_wb.mode;
            rec.ixl      := TRACE_IXL_32;
            rec.pc_rdata := i_wb.pc_rdata;
            rec.pc_wdata := i_wb.pc_next;
        end if;

        if i_retired = '1' and i_trap = '0' then
            rec.valid := '1';

            if reads_rs1 = '1' then
                rec.rs1_addr  := i_wb.rs1_addr;
                rec.rs1_rdata := i_wb.rs1_rdata;
            end if;

            if reads_rs2 = '1' then
                rec.rs2_addr                    := i_wb.rs2_addr;
                rec.rs2_rdata(XLEN - 1 downto 0) := i_wb.rs2_rdata;
            end if;

            if writes_rd = '1' then
                rec.rd_addr(reg_st'range) := i_rd_idx;
                rec.rd_wdata(XLEN - 1 downto 0) := i_rd_data;
            end if;

            if is_load = '1' then
                rec.mem_addr                                := i_wb.mem_addr;
                rec.mem_rmask(byte_mask_st'length - 1 downto 0) := lane_mask;
                rec.mem_rdata(XLEN - 1 downto 0)            := load_lanes;

                if crosses = '1' then
                    rec.mem_rmask(byte_mask_st'length - 1 downto 0) := size_mask;
                    rec.mem_rdata(XLEN - 1 downto 0)            := load_value;
                end if;
            end if;

            if is_store = '1' then
                rec.mem_addr                                := i_wb.mem_addr;
                rec.mem_wmask(byte_mask_st'length - 1 downto 0) := i_wb.mem_wmask;
                rec.mem_wdata(XLEN - 1 downto 0)            := i_wb.mem_wdata;

                -- O store_manager só dá a palavra alinhada de um acesso que cabe nela.
                if crosses = '1' then
                    rec.mem_wmask(byte_mask_st'length - 1 downto 0) := size_mask;
                    rec.mem_wdata(XLEN - 1 downto 0)            := i_wb.rs2_rdata and size_bits;
                end if;
            end if;
        end if;

        -- Uma instrução do Zcmp ou da Zilsd retira uma vez, na última micro-operação (o trace_pair junta o par).
        if i_wb.skip = '1' and i_trap = '0' then
            rec := TRACE_NONE;
        end if;

        o_trace <= rec;

    end process proc_record;

end architecture rtl;
