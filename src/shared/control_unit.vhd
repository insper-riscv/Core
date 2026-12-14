-- =============================================================================
-- Unidade de Controle principal do pipeline RV32IM de 5 estágios
--
-- Decodifica combinacionalmente a instrução de 32 bits (i_inst) vinda do
-- registrador de estágio IF/ID utilizando aliases para os campos opcode,
-- funct3 e funct7 e as constantes semânticas da arquitetura.
--
-- Instruções fora do conjunto base RV32I (como a extensão M com funct7 =
-- FUNCT7_MULDIV ou instruções CSR/Zifencei) produzem um NOP sem efeitos
-- colaterais nesta unidade. Cada extensão tem o seu decodificador, e o
-- decode_hub junta os records.
--
-- O o_dec.claim diz que a instrução é do RV32I. Ele fica em '0' no opcode fora
-- da tabela, no funct3 ou funct7 inválido, na codificação comprimida (bits
-- [1:0] /= "11") e em SYSTEM com funct3 diferente de FUNCT3_PRIV, que é de
-- quem tiver o decodificador (Zicsr, Zimop). SYSTEM que ninguém reivindica é
-- julgado pela trap_unit, que decide ECALL, EBREAK, MRET, WFI e CSRs.
--
-- Os campos uses_rd, uses_rs1 e uses_rs2 dizem pelo opcode quais campos da
-- instrução são registradores, também nas codificações inválidas.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.opcode_consts.all;
use work.funct3_consts.all;
use work.funct7_consts.all;
use work.alu_consts.all;
use work.ext_imm_consts.all;
use work.ext_ram_consts.all;
use work.wb_sel_consts.all;
use work.decode_pkg.all;

entity control_unit is
    port (
        -- Instrução completa de 32 bits vinda do registrador de pipeline IF/ID.
        i_inst        : in    word_st;
        -- Indica salto incondicional (JAL / JALR) para a lógica de desvio no estágio EX.
        o_sel_pc4_alu : out   std_logic;
        -- Seletor do formato de imediato para o extensor de imediato (ext_imm_op_st).
        o_ext_imm_op  : out   ext_imm_op_st;
        -- Seletor da fonte de escrita no estágio WB (ALU, PC+4, memória de dados ou CSR).
        o_wb_sel      : out   wb_sel_st;
        -- Seletor do modo de extensão de leitura da memória de dados (LW, LH, LHU, LB, LBU).
        o_ext_ram_op  : out   ext_ram_op_st;
        -- Seleciona o operando B da ULA ('0' = rs2, '1' = imediato estendido).
        o_sel_rs2_imm : out   std_logic;
        -- Habilita a escrita na memória de dados no estágio MEM.
        o_we_ram      : out   std_logic;
        -- Habilita a leitura da memória de dados no estágio MEM.
        o_re_ram      : out   std_logic;
        -- Habilita o acesso à memória de dados no estágio MEM.
        o_en_ram      : out   std_logic;
        -- Campo funct3 extraído da instrução (bits [14:12]) para multdiv e StoreManager.
        o_funct3      : out   funct3_st;
        -- O que a instrução faz, no record comum a todos os decodificadores.
        o_dec         : out   decode_t
    );
end entity control_unit;

architecture rtl of control_unit is

    -- Campo opcode da instrução (bits [6:0]).
    alias opcode : opcode_st is i_inst(6 downto 0);
    -- Campo funct3 da instrução (bits [14:12]).
    alias funct3 : funct3_st is i_inst(14 downto 12);
    -- Campo funct7 da instrução (bits [31:25]).
    alias funct7 : funct7_st is i_inst(31 downto 25);

    -- Habilita a escrita no banco de registradores.
    signal we_reg     : std_logic;
    -- Seleciona o operando A da ULA ('0' = PC, '1' = rs1).
    signal sel_pc_rs1 : std_logic;
    -- Código de operação da ULA.
    signal alu_op     : alu_op_st;
    -- Indica instrução inexistente em RV32I ('1' = ilegal).
    signal illegal    : std_logic;
    -- A instrução é do opcode SYSTEM.
    signal is_system  : std_logic;
    -- A instrução é do RV32I.
    signal claim      : std_logic;
    -- O campo rd é um número de registrador.
    signal uses_rd    : std_logic;
    -- A instrução lê rs1.
    signal uses_rs1   : std_logic;
    -- A instrução lê rs2.
    signal uses_rs2   : std_logic;

begin

    -- Repassa diretamente o campo extraído por alias para a saída do pipeline.
    o_funct3 <= funct3;

    -- ===========================================================================
    -- Decodificação combinacional das instruções RV32I base
    -- ===========================================================================
    proc_decode_proc : process (i_inst) is
    begin

        -- Valores padrão seguros (NOP sem escrita em registrador nem acesso à memória).
        o_sel_pc4_alu <= '0';
        o_ext_imm_op  <= EXT_IMM_U;
        o_wb_sel      <= WB_SEL_ALU;
        we_reg        <= '0';
        o_ext_ram_op  <= EXT_RAM_LW;
        o_sel_rs2_imm <= '0';
        sel_pc_rs1    <= '0';
        alu_op        <= ALU_ADD;
        o_we_ram      <= '0';
        o_re_ram      <= '0';
        o_en_ram      <= '0';

        case opcode is

            -- -----------------------------------------------------------------------
            -- Instruções aritméticas/lógicas com imediato e shifts (I-type ALU)
            -- -----------------------------------------------------------------------
            when OPCODE_OP_IMM =>

                case funct3 is

                    when FUNCT3_SLLI =>

                        if funct7 = FUNCT7_SLLI then
                            o_ext_imm_op  <= EXT_IMM_I_SHAMT;
                            we_reg        <= '1';
                            o_sel_rs2_imm <= '1';
                            sel_pc_rs1    <= '1';
                            alu_op        <= ALU_SLL;
                        end if;

                    when FUNCT3_SRLI_SRAI =>

                        if funct7 = FUNCT7_SRLI then
                            o_ext_imm_op  <= EXT_IMM_I_SHAMT;
                            we_reg        <= '1';
                            o_sel_rs2_imm <= '1';
                            sel_pc_rs1    <= '1';
                            alu_op        <= ALU_SRL;
                        elsif funct7 = FUNCT7_SRAI then
                            o_ext_imm_op  <= EXT_IMM_I_SHAMT;
                            we_reg        <= '1';
                            o_sel_rs2_imm <= '1';
                            sel_pc_rs1    <= '1';
                            alu_op        <= ALU_SRA;
                        end if;

                    when FUNCT3_ADDI =>

                        o_ext_imm_op  <= EXT_IMM_I;
                        we_reg        <= '1';
                        o_sel_rs2_imm <= '1';
                        sel_pc_rs1    <= '1';
                        alu_op        <= ALU_ADD;

                    when FUNCT3_XORI =>

                        o_ext_imm_op  <= EXT_IMM_I;
                        we_reg        <= '1';
                        o_sel_rs2_imm <= '1';
                        sel_pc_rs1    <= '1';
                        alu_op        <= ALU_XOR;

                    when FUNCT3_ORI =>

                        o_ext_imm_op  <= EXT_IMM_I;
                        we_reg        <= '1';
                        o_sel_rs2_imm <= '1';
                        sel_pc_rs1    <= '1';
                        alu_op        <= ALU_OR;

                    when FUNCT3_ANDI =>

                        o_ext_imm_op  <= EXT_IMM_I;
                        we_reg        <= '1';
                        o_sel_rs2_imm <= '1';
                        sel_pc_rs1    <= '1';
                        alu_op        <= ALU_AND;

                    when FUNCT3_SLTI =>

                        o_ext_imm_op  <= EXT_IMM_I;
                        we_reg        <= '1';
                        o_sel_rs2_imm <= '1';
                        sel_pc_rs1    <= '1';
                        alu_op        <= ALU_SLT;

                    when FUNCT3_SLTIU =>

                        o_ext_imm_op  <= EXT_IMM_I;
                        we_reg        <= '1';
                        o_sel_rs2_imm <= '1';
                        sel_pc_rs1    <= '1';
                        alu_op        <= ALU_SLTU;

                    when others =>

                        null;

                end case;

            -- -----------------------------------------------------------------------
            -- Instruções registrador-registrador do RV32I base (R-type)
            -- -----------------------------------------------------------------------
            when OPCODE_OP =>

                if funct7 = FUNCT7_DEFAULT or funct7 = FUNCT7_ALT then
                    we_reg       <= '1';
                    sel_pc_rs1   <= '1';

                    case funct3 is

                        when FUNCT3_ADD_SUB =>

                            if funct7 = FUNCT7_SUB then
                                alu_op   <= ALU_SUB;
                            else
                                alu_op   <= ALU_ADD;
                            end if;

                        when FUNCT3_SLL =>

                            alu_op   <= ALU_SLL;

                        when FUNCT3_SLT =>

                            alu_op   <= ALU_SLT;

                        when FUNCT3_SLTU =>

                            alu_op   <= ALU_SLTU;

                        when FUNCT3_XOR =>

                            alu_op   <= ALU_XOR;

                        when FUNCT3_SRL_SRA =>

                            if funct7 = FUNCT7_SRA then
                                alu_op   <= ALU_SRA;
                            else
                                alu_op   <= ALU_SRL;
                            end if;

                        when FUNCT3_OR =>

                            alu_op   <= ALU_OR;

                        when FUNCT3_AND =>

                            alu_op   <= ALU_AND;

                        when others =>

                            null;

                    end case;

                end if;

            -- -----------------------------------------------------------------------
            -- Desvios condicionais (B-type)
            -- -----------------------------------------------------------------------
            when OPCODE_BRANCH =>

                o_ext_imm_op <= EXT_IMM_B;
                sel_pc_rs1   <= '1';

                case funct3 is

                    when FUNCT3_BEQ =>

                        alu_op   <= ALU_BEQ;

                    when FUNCT3_BNE =>

                        alu_op   <= ALU_BNE;

                    when FUNCT3_BLT =>

                        alu_op   <= ALU_BLT;

                    when FUNCT3_BGE =>

                        alu_op   <= ALU_BGE;

                    when FUNCT3_BLTU =>

                        alu_op   <= ALU_BLTU;

                    when FUNCT3_BGEU =>

                        alu_op   <= ALU_BGEU;

                    when others =>

                        alu_op   <= ALU_ADD;

                end case;

            -- -----------------------------------------------------------------------
            -- Leitura de memória de dados (I-type Load)
            -- -----------------------------------------------------------------------
            when OPCODE_LOAD =>

                o_ext_imm_op  <= EXT_IMM_I;
                o_wb_sel      <= WB_SEL_RAM;
                we_reg        <= '1';
                o_sel_rs2_imm <= '1';
                sel_pc_rs1    <= '1';
                alu_op        <= ALU_ADD;
                o_re_ram      <= '1';
                o_en_ram      <= '1';

                case funct3 is

                    when FUNCT3_LW =>

                        o_ext_ram_op <= EXT_RAM_LW;

                    when FUNCT3_LH =>

                        o_ext_ram_op <= EXT_RAM_LH;

                    when FUNCT3_LHU =>

                        o_ext_ram_op <= EXT_RAM_LHU;

                    when FUNCT3_LB =>

                        o_ext_ram_op <= EXT_RAM_LB;

                    when FUNCT3_LBU =>

                        o_ext_ram_op <= EXT_RAM_LBU;

                    when others =>

                        o_ext_ram_op <= EXT_RAM_LW;

                end case;

            -- -----------------------------------------------------------------------
            -- Escrita em memória de dados (S-type Store)
            -- -----------------------------------------------------------------------
            when OPCODE_STORE =>

                o_ext_imm_op  <= EXT_IMM_S;
                o_sel_rs2_imm <= '1';
                sel_pc_rs1    <= '1';
                alu_op        <= ALU_ADD;
                o_we_ram      <= '1';
                o_en_ram      <= '1';

            -- -----------------------------------------------------------------------
            -- Carregamento de imediato superior (U-type LUI)
            -- -----------------------------------------------------------------------
            when OPCODE_LUI =>

                o_ext_imm_op  <= EXT_IMM_U;
                we_reg        <= '1';
                o_sel_rs2_imm <= '1';
                alu_op        <= ALU_LUI;

            -- -----------------------------------------------------------------------
            -- Adição de imediato superior ao PC (U-type AUIPC)
            -- -----------------------------------------------------------------------
            when OPCODE_AUIPC =>

                o_ext_imm_op  <= EXT_IMM_U;
                we_reg        <= '1';
                o_sel_rs2_imm <= '1';
                alu_op        <= ALU_ADD;

            -- -----------------------------------------------------------------------
            -- Salto incondicional relativo ao PC (J-type JAL)
            -- -----------------------------------------------------------------------
            when OPCODE_JAL =>

                o_sel_pc4_alu <= '1';
                o_ext_imm_op  <= EXT_IMM_J;
                we_reg        <= '1';
                o_sel_rs2_imm <= '1';
                alu_op        <= ALU_ADD;

            -- -----------------------------------------------------------------------
            -- Salto incondicional indireto via registrador (I-type JALR)
            -- -----------------------------------------------------------------------
            when OPCODE_JALR =>

                o_sel_pc4_alu <= '1';
                o_ext_imm_op  <= EXT_IMM_I;
                we_reg        <= '1';
                o_sel_rs2_imm <= '1';
                sel_pc_rs1    <= '1';
                alu_op        <= ALU_JALR;

            -- -----------------------------------------------------------------------
            -- SYSTEM: o imediato tipo I leva o endereço do CSR ou o código de ECALL, EBREAK, MRET e WFI
            -- -----------------------------------------------------------------------
            when OPCODE_SYSTEM =>

                o_ext_imm_op <= EXT_IMM_I;

            when others =>

                null;

        end case;

    end process proc_decode_proc;

    -- Legalidade da instrução: cada formato lista os funct3 e funct7 que existem.
    proc_legality_proc : process (i_inst) is
    begin

        illegal   <= '1';

        if i_inst(1 downto 0) = OPCODE_LOW_BITS then

            case opcode is

                when OPCODE_LUI | OPCODE_AUIPC | OPCODE_JAL | OPCODE_SYSTEM =>

                    illegal   <= '0';

                when OPCODE_JALR =>

                    if funct3 = FUNCT3_JALR then
                        illegal   <= '0';
                    end if;

                when OPCODE_BRANCH =>

                    if funct3 = FUNCT3_BEQ  or funct3 = FUNCT3_BNE  or funct3 = FUNCT3_BLT or
                       funct3 = FUNCT3_BGE  or funct3 = FUNCT3_BLTU or funct3 = FUNCT3_BGEU then
                        illegal   <= '0';
                    end if;

                when OPCODE_LOAD =>

                    if funct3 = FUNCT3_LB  or funct3 = FUNCT3_LH or funct3 = FUNCT3_LW or
                       funct3 = FUNCT3_LBU or funct3 = FUNCT3_LHU then
                        illegal   <= '0';
                    end if;

                when OPCODE_STORE =>

                    if funct3 = FUNCT3_SB or funct3 = FUNCT3_SH or funct3 = FUNCT3_SW then
                        illegal   <= '0';
                    end if;

                when OPCODE_OP_IMM =>

                    if funct3 = FUNCT3_SLLI then
                        if funct7 = FUNCT7_SLLI then
                            illegal   <= '0';
                        end if;
                    elsif funct3 = FUNCT3_SRLI_SRAI then
                        if funct7 = FUNCT7_SRLI or funct7 = FUNCT7_SRAI then
                            illegal   <= '0';
                        end if;
                    else
                        illegal   <= '0';
                    end if;

                when OPCODE_OP =>

                    if funct7 = FUNCT7_DEFAULT then
                        illegal   <= '0';
                    elsif funct7 = FUNCT7_ALT and (funct3 = FUNCT3_ADD_SUB or funct3 = FUNCT3_SRL_SRA) then
                        illegal   <= '0';
                    end if;

                when OPCODE_MISC_MEM =>

                    if funct3 = FUNCT3_FENCE then
                        illegal   <= '0';
                    end if;

                when others =>

                    null;

            end case;

        end if;

    end process proc_legality_proc;

    -- ===========================================================================
    -- Record de decodificação do RV32I
    -- ===========================================================================
    is_system <= '1' when opcode = OPCODE_SYSTEM else '0';

    claim <= (not illegal) when (is_system = '0' or funct3 = FUNCT3_PRIV) else '0';

    uses_rd <= '1' when (opcode = OPCODE_LUI or opcode = OPCODE_AUIPC or opcode = OPCODE_JAL or
                            opcode = OPCODE_JALR or opcode = OPCODE_LOAD or opcode = OPCODE_OP_IMM or
                            opcode = OPCODE_OP or (is_system = '1' and funct3 /= FUNCT3_PRIV)) else
               '0';

    uses_rs1 <= '1' when (opcode = OPCODE_JALR or opcode = OPCODE_BRANCH or opcode = OPCODE_LOAD or
                             opcode = OPCODE_STORE or opcode = OPCODE_OP_IMM or opcode = OPCODE_OP or
                             (is_system = '1' and funct3(2) = '0' and funct3 /= FUNCT3_PRIV)) else
                '0';

    uses_rs2 <= '1' when (opcode = OPCODE_BRANCH or opcode = OPCODE_STORE or opcode = OPCODE_OP) else '0';

    o_dec <=
    (
        claim      => claim,
        unit       => (UNIT_ALU => claim, others => '0'),
        op         => alu_op,
        opcode     => opcode,
        uses_rd    => uses_rd,
        uses_rs1   => uses_rs1,
        uses_rs2   => uses_rs2,
        we_rd      => we_reg,
        sel_pc_rs1 => sel_pc_rs1,
        -- A detecção de hazard espera o load em rs1 em todo SYSTEM, também nos que não leem o registrador
        hold_rs1   => is_system,
        hint       => '0',
        set_op     => '0',
        set_opcode => '0'
    );

end architecture rtl;
