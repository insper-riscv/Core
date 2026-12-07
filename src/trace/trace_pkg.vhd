-- =============================================================================
-- Registro de instruções retiradas (trace_pkg)
--
-- Tipo da porta de trace do núcleo (o_trace), uma instrução retirada por vez, no
-- formato do RISC-V Formal Interface (RVFI) e na ordem dos campos dele. Com o
-- generic has_trace em false o núcleo mantém a porta em TRACE_NONE (tudo em zero);
-- o conteúdo e a regra de cada campo estão em docs/pt-br/pipeline/TRACE.md.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.byte_mask_consts.all;

package trace_pkg is

    -- Contador de ordem da instrução retirada (campo order do RVFI), 64 bits.
    subtype trace_order_st is std_logic_vector(63 downto 0);
    -- Palavra da instrução retirada (campo insn do RVFI), sempre de 32 bits.
    subtype trace_insn_st is std_logic_vector(31 downto 0);
    -- Modo de privilégio (campo mode do RVFI): 3 é o modo máquina, o único do núcleo.
    subtype trace_mode_st is std_logic_vector(1 downto 0);
    -- Largura do registrador de usuário (campo ixl do RVFI): 1 é XLEN de 32 bits.
    subtype trace_ixl_st is std_logic_vector(1 downto 0);

    -- Uma instrução retirada, com os campos e a ordem do RVFI.
    type trace_t is record
        -- Há uma instrução retirada neste ciclo; os demais campos só valem com ele em '1'.
        valid     : std_logic;
        -- Número de ordem da instrução, de 0 em diante, sem salto.
        order     : trace_order_st;
        -- Palavra da instrução, como foi buscada.
        insn      : trace_insn_st;
        -- A instrução gerou uma exceção síncrona e não escreveu registrador nem memória.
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
        -- Valor lido no segundo registrador fonte, depois do adiantamento.
        rs2_rdata : word_st;
        -- Índice do registrador escrito, zero se a instrução não escreve registrador.
        rd_addr   : reg_field_st;
        -- Valor escrito no registrador destino, zero se rd_addr é zero.
        rd_wdata  : word_st;
        -- Endereço da instrução.
        pc_rdata  : word_st;
        -- Endereço da instrução seguinte na ordem de execução.
        pc_wdata  : word_st;
        -- Endereço do acesso à memória, alinhado à palavra, zero sem acesso.
        mem_addr  : word_st;
        -- Bytes lidos da palavra em mem_addr, um bit por byte.
        mem_rmask : byte_mask_st;
        -- Bytes escritos na palavra em mem_addr, um bit por byte.
        mem_wmask : byte_mask_st;
        -- Palavra lida em mem_addr, com os bytes de mem_rmask.
        mem_rdata : word_st;
        -- Palavra escrita em mem_addr, com os bytes de mem_wmask.
        mem_wdata : word_st;
    end record trace_t;

    -- Registro sem instrução retirada: todos os campos em zero. É o valor da porta com has_trace em false.
    constant TRACE_NONE : trace_t := (
        valid     => '0',
        order     => (others => '0'),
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

end package trace_pkg;
