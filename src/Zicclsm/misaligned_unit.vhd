-- =============================================================================
-- Unidade de acesso desalinhado que cruza a palavra (extensão Zicclsm)
--
-- Executa em duas etapas, no estágio MEM, o load ou store que ocupa duas
-- palavras de 32 bits da memória principal: LW e SW nos offsets 1 a 3, e LH,
-- LHU e SH no offset 3. O acesso é dividido em:
--
--   Etapa 1 (i_valid com o_second = '0'): endereço da palavra que contém o
--     primeiro byte, com os bytes do dado e da máscara que cabem nela. O
--     pipeline fica parado (o_stall = '1') até a etapa concluir.
--   Etapa 2 (o_second = '1'): endereço da palavra seguinte (primeira + 4), com
--     os bytes restantes. A instrução sai do estágio MEM quando o pipeline
--     avança, como qualquer acesso alinhado.
--
-- A etapa 1 conclui quando o escravo está pronto (a memória de dados interna responde em um
-- ciclo e a SDRAM, quando i_ready = '1') e a memória avança (i_advance = '1').
-- O dado lido da etapa 1 chega ao ciclo seguinte e é guardado em o_first_word
-- no primeiro ciclo da etapa 2, e só nele, mesmo que um stall de EX segure a
-- etapa por vários ciclos; o dado lido da etapa 2 chega no estágio WB, onde o
-- stage_wb o junta com o_first_word.
--
-- Loads e stores que não cruzam a palavra passam sem alteração (o_cross = '0').
-- O store chega ao estágio MEM já deslocado pelo store_manager: o SW traz o
-- registrador inteiro e o SH no offset 3 traz a meia palavra em [31:16].
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.byte_mask_consts.all;
use work.ext_dmem_consts.all;
use work.mem_map_consts.all;

entity misaligned_unit is
    generic (
        -- A região do endereço e o cruzamento da palavra vêm registrados pelas portas i_is_sdram e i_cross_flag, em
        -- vez de serem decodificados de i_addr e dos controles do acesso.
        flags_registered : boolean := false
    );
    port (
        -- Sinal de clock principal.
        i_clk        : in    std_logic;
        -- Reset assíncrono ativo em '1'.
        i_rst        : in    std_logic;
        -- Bit de validade da instrução no estágio MEM.
        i_valid      : in    std_logic;
        -- Habilitação geral de acesso à memória da instrução em MEM.
        i_en         : in    std_logic;
        -- A instrução em MEM é um load.
        i_re         : in    std_logic;
        -- A instrução em MEM é um store.
        i_we         : in    std_logic;
        -- Operação de extensão do load em MEM (EXT_DMEM_LW, EXT_DMEM_LH, EXT_DMEM_LHU, EXT_DMEM_LB, EXT_DMEM_LBU).
        i_ext_op     : in    ext_dmem_op_st;
        -- Máscara de bytes do store em MEM, como saiu do store_manager.
        i_byte_mask  : in    byte_mask_st;
        -- O endereço efetivo cai na janela externa, a SDRAM (com flags_registered).
        i_is_sdram   : in    std_logic := '0';
        -- O acesso em MEM cruza a palavra, decidido em EX e registrado em EX/MEM (com flags_registered).
        i_cross_flag : in    std_logic := '0';
        -- Endereço efetivo do acesso em MEM.
        i_addr       : in    word_st;
        -- Dado do store em MEM, como saiu do store_manager.
        i_store_data : in    word_st;
        -- Sinaliza que o escravo externo SDRAM concluiu a transação atual.
        i_ready      : in    std_logic;
        -- A memória avança neste ciclo (o pipeline não está parado por multdiv nem por espera da SDRAM).
        i_advance    : in    std_logic;
        -- O pipeline avança neste ciclo e a instrução deixa o estágio MEM.
        i_base_run   : in    std_logic;
        -- Palavra lida da memória de dados interna.
        i_dmem_rdata : in    word_st;
        -- Palavra lida da SDRAM.
        i_ext_rdata  : in    word_st;
        -- A instrução em MEM cruza a palavra e é executada por esta unidade.
        o_cross      : out   std_logic;
        -- Estamos na etapa 1 de um acesso que cruza: o pipeline deve esperar.
        o_stall      : out   std_logic;
        -- Endereço da etapa corrente (palavra da etapa 1 ou palavra seguinte na etapa 2).
        o_addr       : out   word_st;
        -- Dado de escrita da etapa corrente.
        o_data       : out   word_st;
        -- Máscara de bytes da etapa corrente (zero em loads).
        o_mask       : out   byte_mask_st;
        -- Palavra lida na etapa 1, retida para o estágio WB.
        o_first_word : out   word_st;
        -- A etapa 1 conclui neste ciclo, e o próximo acesso apresentado é o da segunda palavra.
        o_step_done  : out   std_logic
    );
end entity misaligned_unit;

architecture rtl of misaligned_unit is

    -- Dois bits menos significativos do endereço efetivo: posição do primeiro byte na palavra.
    signal offset        : byte_offset_st;
    -- O load ou o store ocupa duas palavras (LW e SW fora do offset 0, LH, LHU e SH no offset 3).
    signal access_cross  : std_logic;
    -- O acesso cruza a palavra e a unidade está ligada.
    signal cross         : std_logic;
    -- O endereço pertence à janela da SDRAM.
    signal is_sdram      : std_logic;
    -- A etapa corrente pode concluir: a memória de dados interna sempre, a SDRAM quando o escravo está pronto.
    signal step_ok       : std_logic;
    -- '1' durante a etapa 2.
    signal second        : std_logic;
    -- A etapa 1 conclui neste ciclo.
    signal first_done    : std_logic;
    -- Habilita a mudança de etapa.
    signal second_enable : std_logic;
    -- Primeiro ciclo da etapa 2: o único em que a saída da memória ainda é a palavra da etapa 1.
    signal second_start  : std_logic;
    -- Dado do store ajustado para 32 bits, sem o deslocamento do store_manager.
    signal raw_data      : word_st;
    -- Máscara de bytes do store sem deslocamento (1111 para SW, 0011 para SH).
    signal raw_mask      : byte_mask_st;
    -- Dado do store posicionado no par de palavras (etapa 2 nos bits [63:32]).
    signal data64        : std_logic_vector((2 * XLEN) - 1 downto 0);
    -- Máscara do store posicionada no par de palavras (etapa 2 nos bits [7:4]).
    signal mask8         : std_logic_vector(7 downto 0);
    -- Palavra seguinte à do primeiro byte.
    signal next_word     : unsigned((XLEN - 3) downto 0);
    -- Palavra seguinte à do primeiro byte, registrada no ciclo da etapa 1 para a etapa 2 usá-la sem o somador.
    signal next_word_q   : std_logic_vector((XLEN - 3) downto 0);
    -- Palavra lida pela região do acesso, a ser guardada na etapa 2.
    signal region_rdata  : word_st;

begin

    offset <= i_addr(1 downto 0);

    -- Com os flags registrados o cruzamento já vem decidido de EX; sem eles sai dos controles do acesso em MEM.
    access_cross <= i_cross_flag when flags_registered else is_cross_access(i_re, i_we, i_ext_op, i_byte_mask, offset);

    cross <= (i_valid and i_en and access_cross) when ISA_ZICCLSM else '0';

    is_sdram <= i_is_sdram when flags_registered else
                '1' when is_external_addr(unsigned(i_addr)) else
                '0';
    step_ok  <= '1' when (is_sdram = '0' or i_ready = '1') else '0';

    first_done    <= cross and (not second) and step_ok and i_advance;
    second_enable <= first_done or (second and i_base_run);

    inst_second_ff : entity work.flip_flop
        port map (
            i_d      => first_done,
            o_d      => second,
            i_enable => second_enable,
            i_clk    => i_clk,
            i_rst    => i_rst
        );

    -- A memória de dados interna responde ao endereço do ciclo anterior, então no primeiro ciclo da etapa 2 ela ainda
    -- entrega a palavra da etapa 1 e nos seguintes a da etapa 2. Se a etapa 2 for segurada por um stall de EX, como uma
    -- multiplicação, o registrador não pode continuar capturando, ou perde a primeira palavra.
    inst_second_start_ff : entity work.flip_flop
        port map (
            i_d      => first_done,
            o_d      => second_start,
            i_enable => '1',
            i_clk    => i_clk,
            i_rst    => i_rst
        );

    raw_data <= i_store_data when i_byte_mask = BYTE_MASK_WORD else
                std_logic_vector(resize(unsigned(i_store_data(XLEN / 2 + 15 downto 16)), raw_data'length));
    raw_mask <= BYTE_MASK_WORD when i_byte_mask = BYTE_MASK_WORD else BYTE_MASK_HALF_LOW;

    data64 <= std_logic_vector(shift_left(resize(unsigned(raw_data), data64'length),
                                          BYTE_WIDTH * to_integer(unsigned(offset))));
    mask8  <= std_logic_vector(shift_left(resize(unsigned(raw_mask), mask8'length), to_integer(unsigned(offset))));

    next_word <= unsigned(i_addr((XLEN - 1) downto 2)) + 1;

    o_cross <= cross;
    o_step_done <= first_done;
    o_stall <= cross and (not second);
    o_addr  <= i_addr when second = '0' else next_word_q & BYTE_OFFSET_0;
    o_data  <= data64(XLEN - 1 downto 0) when second = '0' else data64((2 * XLEN) - 1 downto XLEN);
    o_mask  <= BYTE_MASK_NONE when i_we = '0' else
               mask8(3 downto 0) when second = '0' else
               mask8(7 downto 4);

    -- O endereço do acesso fica estável nos dois ciclos da etapa 1 e da etapa 2, então a palavra seguinte capturada no
    -- fim da etapa 1 vale durante toda a etapa 2, e o incremento sai do caminho do endereço da memória.
    inst_next_word_reg : entity work.generic_register
        generic map (
            data_width => next_word_q'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => '1',
            i_d      => std_logic_vector(next_word),
            o_d      => next_word_q
        );

    region_rdata <= i_ext_rdata when is_sdram = '1' else i_dmem_rdata;

    inst_first_word_reg : entity work.generic_register
        generic map (
            data_width => word_st'length
        )
        port map (
            i_clk    => i_clk,
            i_rst    => i_rst,
            i_enable => second_start,
            i_d      => region_rdata,
            o_d      => o_first_word
        );

end architecture rtl;
