-- =============================================================================
-- Registro de instruções retiradas (trace_pkg)
--
-- Tipo da porta de trace do núcleo (o_trace), uma instrução retirada por vez, no
-- formato do RISC-V Formal Interface (RVFI) e na ordem dos campos dele. Com o
-- generic rvfi_trace em false o núcleo mantém a porta em TRACE_NONE (tudo em zero);
-- o conteúdo e a regra de cada campo estão em docs/pt-br/pipeline/TRACE.md.
--
-- Com ISA_ZILSD uma instrução pode mover um par de registradores e 8 bytes, então os
-- campos de dado e de máscara têm o dobro da largura (TRACE_PARTS palavras).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.utils_pkg.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.byte_mask_consts.all;

package trace_pkg is

    -- Palavra da instrução retirada (campo insn do RVFI), sempre de 32 bits.
    subtype trace_insn_st is std_logic_vector(31 downto 0);
    -- Modo de privilégio (campo mode do RVFI): 3 é o modo máquina e 0 o modo usuário.
    subtype trace_mode_st is std_logic_vector(1 downto 0);
    -- Largura do registrador de usuário (campo ixl do RVFI): 1 é XLEN de 32 bits.
    subtype trace_ixl_st is std_logic_vector(1 downto 0);

    -- Valor do campo mode: modo máquina.
    constant TRACE_MODE_MACHINE : trace_mode_st := "11";
    -- Valor do campo mode: modo usuário.
    constant TRACE_MODE_USER : trace_mode_st := "00";
    -- Valor do campo ixl: XLEN de 32 bits.
    constant TRACE_IXL_32 : trace_ixl_st := "01";

    -- Código de causa de um trap, sem o bit de interrupção do mcause.
    subtype trace_cause_st is std_logic_vector(4 downto 0);

    -- Palavras que uma instrução retirada move: o par da Zilsd move duas.
    constant TRACE_PARTS : natural := pick(ISA_ZILSD, 2, 1);
    -- Valor de registrador ou de memória do registro, com o par na metade alta.
    subtype trace_data_st is std_logic_vector((TRACE_PARTS * XLEN) - 1 downto 0);
    -- Máscara de bytes do registro, um bit por byte de trace_data_st.
    subtype trace_mask_st is std_logic_vector((TRACE_PARTS * byte_mask_st'length) - 1 downto 0);

    -- Uma instrução retirada, com os campos e a ordem do RVFI.
    type trace_t is record
        -- Há uma instrução retirada neste ciclo, a mesma de o_retire; os demais campos só valem com ele em '1'.
        valid     : std_logic;
        -- Palavra da instrução, como foi buscada.
        insn      : trace_insn_st;
        -- A instrução gerou uma exceção síncrona e não escreveu registrador nem memória; sai com valid em '0', nunca
        -- junto de o_retire, e só insn e pc_rdata valem.
        trap      : std_logic;
        -- A instrução é a última antes de o núcleo parar (sem uso: o núcleo não para).
        halt      : std_logic;
        -- A instrução é a primeira do tratador de uma interrupção ou de uma exceção.
        intr      : std_logic;
        -- Modo de privilégio em que a instrução foi executada.
        mode      : trace_mode_st;
        -- Largura de XLEN em que a instrução foi executada.
        ixl       : trace_ixl_st;
        -- Índice do primeiro registrador fonte, zero se a instrução não o lê.
        rs1_addr  : reg_field_st;
        -- Índice do segundo registrador fonte, zero se a instrução não o lê.
        rs2_addr  : reg_field_st;
        -- Valor lido no primeiro registrador fonte, depois do adiantamento.
        rs1_rdata : word_st;
        -- Valor lido no segundo registrador fonte, depois do adiantamento; num sd, o par, com o ímpar na metade alta.
        rs2_rdata : trace_data_st;
        -- Índice do registrador escrito, zero se a instrução não escreve registrador; num ld, o par do par.
        rd_addr   : reg_field_st;
        -- Valor escrito no registrador destino, zero se rd_addr é zero; num ld, o par, com o ímpar na metade alta.
        rd_wdata  : trace_data_st;
        -- Endereço da instrução.
        pc_rdata  : word_st;
        -- Endereço da instrução seguinte na ordem de execução.
        pc_wdata  : word_st;
        -- Endereço efetivo do acesso à memória, em bytes e sem alinhar, zero sem acesso.
        mem_addr  : word_st;
        -- Bytes lidos da palavra que contém mem_addr, um bit por byte.
        mem_rmask : trace_mask_st;
        -- Bytes escritos da palavra que contém mem_addr, um bit por byte.
        mem_wmask : trace_mask_st;
        -- Palavra lida que contém mem_addr, válida nos bytes de mem_rmask; num ld, os 8 bytes a partir de mem_addr.
        mem_rdata : trace_data_st;
        -- Palavra escrita que contém mem_addr, válida nos bytes de mem_wmask; num sd, os 8 bytes a partir de mem_addr.
        mem_wdata : trace_data_st;
    end record trace_t;

    -- Registro sem instrução retirada: todos os campos em zero. É o valor da porta com rvfi_trace em false.
    constant TRACE_NONE : trace_t := (
        valid     => '0',
        insn      => (others => '0'),
        trap      => '0',
        halt      => '0',
        intr      => '0',
        mode      => (others => '0'),
        ixl       => (others => '0'),
        rs1_addr  => (others => '0'),
        rs2_addr  => (others => '0'),
        rs1_rdata => (others => '0'),
        rs2_rdata => (others => '0'),
        rd_addr   => (others => '0'),
        rd_wdata  => (others => '0'),
        pc_rdata  => (others => '0'),
        pc_wdata  => (others => '0'),
        mem_addr  => (others => '0'),
        mem_rmask => (others => '0'),
        mem_wmask => (others => '0'),
        mem_rdata => (others => '0'),
        mem_wdata => (others => '0')
    );

    -- Dados da instrução que o núcleo leva em paralelo ao pipeline, de ID até WB, para montar o registro (trace_t).
    -- São os valores como existem em EX; as regras de zerar campos e escolher o pc seguinte entram com o registro.
    type trace_wb_t is record
        -- Palavra da instrução, como foi buscada.
        insn      : trace_insn_st;
        -- Endereço da instrução.
        pc_rdata  : word_st;
        -- Endereço da instrução seguinte pelo fluxo de EX: o alvo do desvio ou do salto tomado, ou pc + 4.
        pc_next   : word_st;
        -- Índice do primeiro registrador fonte, como a instrução o codifica.
        rs1_addr  : reg_field_st;
        -- Índice do segundo registrador fonte, como a instrução o codifica.
        rs2_addr  : reg_field_st;
        -- Valor do primeiro fonte depois do adiantamento.
        rs1_rdata : word_st;
        -- Valor do segundo fonte depois do adiantamento.
        rs2_rdata : word_st;
        -- Endereço efetivo calculado em EX (a soma do somador da ULA), em bytes e sem alinhar.
        mem_addr  : word_st;
        -- Palavra alinhada que o store escreve.
        mem_wdata : word_st;
        -- Bytes que o store escreve, um bit por byte.
        mem_wmask : byte_mask_st;
        -- A instrução é a primeira a sair de EX depois de um trap tomado, a primeira do tratador.
        intr      : std_logic;
        -- Micro-operação do Zcmp ou da Zilsd que não é a última: não gera registro de retirada próprio.
        skip      : std_logic;
        -- O hart está no modo de depuração, ou entra nele, no ciclo desta instrução ou bolha: nada dela é informado.
        debug     : std_logic;
        -- Modo de privilégio em que a instrução foi executada.
        mode      : trace_mode_st;
        -- O desvio condicional ou o salto com o destino no binário foi tomado em EX.
        taken     : std_logic;
        -- A instrução, ou a micro-operação, lê a memória de dados.
        is_load   : std_logic;
        -- A instrução, ou a micro-operação, escreve a memória de dados.
        is_store  : std_logic;
        -- Os dois bits baixos do funct3, o tamanho do acesso: byte, meia palavra ou palavra.
        mem_size  : byte_offset_st;
        -- Resultado de EX; numa instrução CSR, o valor lido do CSR.
        result    : word_st;
        -- Código de causa do trap, válido na exceção e na interrupção.
        cause     : trace_cause_st;
        -- Valor do trap (mtval), válido na exceção.
        tval      : word_st;
    end record trace_wb_t;

    -- Dados em zero: o valor de trace_wb_t sem instrução e o da saída do núcleo com rvfi_trace em false.
    constant TRACE_WB_NONE : trace_wb_t := (
        insn      => (others => '0'),
        pc_rdata  => (others => '0'),
        pc_next   => (others => '0'),
        rs1_addr  => (others => '0'),
        rs2_addr  => (others => '0'),
        rs1_rdata => (others => '0'),
        rs2_rdata => (others => '0'),
        mem_addr  => (others => '0'),
        mem_wdata => (others => '0'),
        mem_wmask => (others => '0'),
        intr      => '0',
        skip      => '0',
        debug     => '0',
        mode      => (others => '0'),
        taken     => '0',
        is_load   => '0',
        is_store  => '0',
        mem_size  => (others => '0'),
        result    => (others => '0'),
        cause     => (others => '0'),
        tval      => (others => '0')
    );

end package trace_pkg;
