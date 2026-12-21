-- =============================================================================
-- Estágio IF (Instruction Fetch) do Pipeline RV32
--
-- Encapsula a lógica de busca de instruções do primeiro estágio do pipeline:
--   1. Seleção da fonte do próximo PC (PC + 4, alvo de branch/JAL, alvo de JALR
--      ou endereço de redirecionamento de trap/MRET/FENCE.I).
--   2. Instanciação da unidade pc_fetch (registrador de PC e somador PC + 4).
--   3. Decodificação combinacional do espaço de endereços de código entre
--      BOOT_MEMORY, memória de instruções direta e cache de instruções externa (barramento) usando as
--      constantes centralizadas em mem_map_consts. Um PC acima de ADDR_BITS não vai à
--      cache: a instrução entregue é zero, uma codificação ilegal, e com PRIV_ACCESS_FAULTS
--      o estágio EX gera a falha de busca.
--   4. Controle de espera da cache de instruções (if_wait) e invalidação por
--      instrução FENCE.I (o_ic_inval).
--   5. Com ISA_ZCA, o PC anda de 2 ou de 4 e o alinhador (fetch_aligner) monta a instrução: o endereço
--      lido é o de uma palavra (fetch_addr), que pode ser a seguinte à do PC, e a região é decodificada dele.
--   6. Com ISA_ZCMT, a mesma porta lê a entrada da tabela de saltos que o sequenciador do ID pede (i_tbl_fetch),
--      com o PC e o alinhador parados.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.pc_src_consts.all;
use work.mem_map_consts.all;

entity stage_if is
    generic (
        -- Endereço adiantado às memórias de instrução (ver pc_fetch): o_if_addr_nx traz o PC do ciclo seguinte, e a
        -- instrução do alvo de um desvio, salto ou exceção chega um ciclo depois.
        early_fetch_addr : boolean := false
    );
    port (
        -- Sinal de clock principal do processador.
        i_clk              : in    std_logic;
        -- Sinal de reset ativo em '1'.
        i_rst              : in    std_logic;
        -- Habilitação de escrita do PC vinda da unidade de detecção de hazards (HDU).
        i_hdu_pc_we        : in    std_logic;
        -- Indica que os estágios iniciais do pipeline estão aptos a avançar neste ciclo.
        i_pipe_run         : in    std_logic;
        -- Indica desvio condicional tomado ou salto JAL decidido no estágio EX.
        i_ex_branch_taken  : in    std_logic;
        -- Indica salto indireto JALR decidido no estágio EX.
        i_ex_jalr_taken    : in    std_logic;
        -- Indica tomada de exceção síncrona decidida no estágio EX.
        i_trap_take        : in    std_logic;
        -- Indica retorno de exceção (MRET) decidido no estágio EX.
        i_mret_take        : in    std_logic;
        -- Indica conclusão de instrução FENCE.I decidida no estágio EX.
        i_fencei_take      : in    std_logic;
        -- Pulso de invalidação da cache de instruções (conclusão de FENCE.I, mesmo que descartada em EX).
        i_ic_inval         : in    std_logic;
        -- O registrador IF/ID carrega neste ciclo.
        i_ifid_en          : in    std_logic;
        -- O registrador IF/ID é limpo neste ciclo.
        i_flush_if_id      : in    std_logic;
        -- PC da instrução que está em IF/ID (endereço a repetir se a cache não a tinha).
        i_ifid_pc          : in    word_st;
        -- Endereço alvo calculado no estágio EX para branch condicional ou JAL.
        i_branch_target    : in    word_st;
        -- Endereço alvo calculado no estágio EX para salto indireto JALR.
        i_jalr_target      : in    word_st;
        -- Endereço de redirecionamento prioritário (mtvec, mepc ou PC + 4 pós-FENCE.I).
        i_redirect_pc      : in    word_st;
        -- Palavra de instrução retornada pela memória BOOT_MEMORY.
        i_boot_memory_data : in    word_st;
        -- Palavra de instrução retornada pela memória de instruções (porta 1).
        i_imem_data        : in    word_st;
        -- Palavra de instrução retornada pela cache de instruções externa (barramento).
        i_ic_data          : in    word_st;
        -- Indica que a cache de instruções externa possui a palavra válida para o PC atual.
        i_ic_ready         : in    std_logic;
        -- A porta de instruções lê i_tbl_addr no lugar do endereço de busca (entrada da tabela do Zcmt).
        i_tbl_fetch        : in    std_logic := '0';
        -- Endereço da entrada da tabela do Zcmt.
        i_tbl_addr         : in    word_st   := (others => '0');
        -- Palavra lida em i_tbl_addr (zero além de ADDR_BITS).
        o_tbl_word         : out   word_st;
        -- A palavra de o_tbl_word vale neste ciclo, um ciclo ou mais depois de i_tbl_fetch subir.
        o_tbl_ready        : out   std_logic;
        -- Endereço atual do Program Counter (enviado ao registrador IF/ID).
        o_pc               : out   word_st;
        -- Endereço da instrução seguinte, PC + 4 ou PC + 2 numa instrução de 16 bits (enviado ao registrador IF/ID).
        o_pc4              : out   word_st;
        -- Instrução selecionada (enviada ao registrador IF/ID): a de 32 bits, ou a de 16 bits nos bits [15:0].
        o_instr            : out   word_st;
        -- Indica que a instrução entregue em o_instr é válida (não está em espera de I-cache).
        o_instr_valid      : out   std_logic;
        -- Endereço de busca enviado às memórias de instrução externas.
        o_if_addr          : out   addr_st;
        -- Endereço que as memórias de instrução leem na borda deste ciclo, o PC do ciclo seguinte (com
        -- early_fetch_addr).
        o_if_addr_nx       : out   addr_st;
        -- Habilitação de leitura das memórias de instrução externas.
        o_if_rden          : out   std_logic;
        -- Indica que o endereço de busca pertence à região atendida pela I-cache (barramento).
        o_ic_sel           : out   std_logic;
        -- Pulso que comanda a invalidação da cache de instruções externa (FENCE.I).
        o_ic_inval         : out   std_logic;
        -- Repete a busca da instrução de IF/ID, que a cache de instruções não tinha: o PC volta a ela e IF/ID é limpo.
        o_replay           : out   std_logic
    );
end entity stage_if;

architecture rtl of stage_if is

    -- Valor atual do PC lido internamente para decodificação de região de memória.
    signal if_pc             : word_st;
    -- Seletor de 2 bits da fonte do próximo PC (PC_SRC_*).
    signal pc_src            : pc_src_st;
    -- Habilitação efetiva de escrita no registrador PC.
    signal pc_write_en       : std_logic;
    -- Desvio ou salto de EX tomado e liberado pelo pipeline.
    signal late_take         : std_logic;
    -- Indica que o endereço atual do PC aponta para a BOOT_MEMORY.
    signal is_boot_memory_if : std_logic;
    -- Indica que o endereço atual do PC passa de ADDR_BITS bits.
    signal if_beyond         : std_logic;
    -- Indica que o endereço atual do PC aponta para uma região atendida pelo barramento.
    signal if_in_sdram       : std_logic;
    -- Indica que a busca em região atendida pelo barramento está aguardando resposta da I-cache.
    signal if_wait           : std_logic;
    -- A instrução carregada em IF/ID veio sem resposta da I-cache e tem de ser buscada de novo.
    signal miss_q            : std_logic := '0';
    -- Repetição da busca neste ciclo.
    signal replay            : std_logic;
    -- O PC acaba de ser carregado com um alvo de EX e as memórias leram o endereço sequencial (com early_fetch_addr).
    signal late_q            : std_logic;
    -- Valor de PC + 4.
    signal pc4               : word_st;
    -- O endereço adiantado completo do PC.
    signal addr_nx           : word_st;
    -- Endereço que as memórias de instrução leem: o PC, ou a palavra pedida pelo alinhador (Zca).
    signal fetch_addr        : word_st;
    -- A porta de instruções lê a tabela do Zcmt neste ciclo.
    signal tbl_fetch         : std_logic;
    -- Endereço da porta de instruções neste ciclo: a busca, ou a entrada da tabela.
    signal port_addr         : word_st;
    -- Endereço a ler no ciclo seguinte.
    signal fetch_addr_nx     : word_st;
    -- Palavra devolvida pela memória de instruções selecionada.
    signal mem_word          : word_st;
    -- A instrução deste ciclo precisa da palavra lida da memória.
    signal needs_word        : std_logic;
    -- A instrução atual tem 16 bits.
    signal half              : std_logic;
    -- A instrução atual ainda está incompleta (metade alta na palavra seguinte).
    signal partial           : std_logic;
    -- O PC é redirecionado neste ciclo.
    signal pc_kill           : std_logic;
    -- O alinhador pode avançar neste ciclo.
    signal align_advance     : std_logic;

begin

    -- Seleção prioritária da fonte do próximo PC.
    pc_src <= PC_SRC_REDIRECT when (i_trap_take = '1' or i_mret_take = '1' or i_fencei_take = '1') else
              PC_SRC_PC4;

    -- O desvio ou salto decidido em EX é a última decisão do ciclo: vai direto ao seletor final e à habilitação do PC,
    -- sem passar por i_pc_src nem por pc_write_en.
    late_take <= (i_ex_branch_taken or i_ex_jalr_taken) and i_pipe_run;

    -- O PC avança quando liberado pela HDU e sem espera de I-cache, ou imediatamente em redirecionamentos.
    -- O PC avança sem esperar a I-cache: a resposta tardia (i_ic_ready) só marca a instrução de IF/ID como sem
    -- resposta, e o PC volta a ela no ciclo seguinte (replay). Assim a saída das RAMs da cache chega só a dois
    -- registradores.
    pc_write_en <= i_hdu_pc_we;

    replay   <= miss_q and i_hdu_pc_we;
    o_replay <= replay;

    proc_miss_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_flush_if_id = '1' then
                miss_q <= '0';
            elsif i_ifid_en = '1' then
                miss_q <= if_wait;
            end if;
        end if;

    end process proc_miss_proc;

    inst_pc_fetch : entity work.pc_fetch
        generic map (
            early_fetch_addr => early_fetch_addr
        )
        port map (
            i_clk           => i_clk,
            i_rst           => i_rst,
            i_pc_we         => pc_write_en,
            i_pc_src        => pc_src,
            i_branch_target => i_branch_target,
            i_jalr_target   => i_jalr_target,
            i_redirect_pc   => i_redirect_pc,
            i_replay        => replay,
            i_replay_pc     => i_ifid_pc,
            i_late_take     => late_take,
            i_late_jalr     => i_ex_jalr_taken,
            o_pc            => if_pc,
            i_half          => half,
            i_hold          => partial,
            o_pc4           => pc4,
            o_pc_seq        => o_pc4,
            o_addr_nx       => addr_nx,
            o_late_q        => late_q
        );

    mem_word <= i_boot_memory_data when is_boot_memory_if = '1' else
                i_ic_data when if_in_sdram = '1' else
                i_imem_data;

    pc_kill       <= replay or late_take or i_trap_take or i_mret_take or i_fencei_take;
    align_advance <= i_hdu_pc_we and (not late_q);

    gen_align : if ISA_ZCA generate

        inst_fetch_aligner : entity work.fetch_aligner
            port map (
                i_clk           => i_clk,
                i_rst           => i_rst,
                i_pc            => if_pc,
                i_pc4           => pc4,
                i_word          => mem_word,
                i_beyond        => if_beyond,
                i_wait          => if_wait,
                i_advance       => align_advance,
                i_kill          => pc_kill,
                o_fetch_addr    => fetch_addr,
                o_fetch_addr_nx => fetch_addr_nx,
                o_needs_word    => needs_word,
                o_instr         => o_instr,
                o_half          => half,
                o_partial       => partial
            );

        -- A repetição volta ao endereço da instrução de IF/ID, com o registrador do alinhador descartado.
        o_if_addr_nx <= port_addr(addr_st'range) when (not early_fetch_addr or tbl_fetch = '1') else
                        i_ifid_pc(ADDR_BITS - 1 downto 2) & "00" when replay = '1' else
                        fetch_addr_nx(addr_st'range) when align_advance = '1' else
                        fetch_addr(addr_st'range);

    end generate gen_align;

    gen_no_align : if not ISA_ZCA generate
        fetch_addr    <= if_pc;
        fetch_addr_nx <= addr_nx;
        needs_word    <= '1';
        half          <= '0';
        partial       <= '0';
        o_instr       <= (others => '0') when if_beyond = '1' else mem_word;
        o_if_addr_nx  <= addr_nx(addr_st'range);
    end generate gen_no_align;

    tbl_fetch <= i_tbl_fetch when ISA_ZCMT else '0';
    port_addr <= i_tbl_addr when tbl_fetch = '1' else fetch_addr;

    is_boot_memory_if <= '1' when is_boot_addr(unsigned(port_addr)) else '0';
    if_beyond         <= '1' when is_beyond_addr(unsigned(port_addr)) else '0';
    if_in_sdram       <= '1' when (is_boot_memory_if = '0' and
                                      is_external_addr(unsigned(port_addr))) else
                         '0';
    -- No ciclo depois de um alvo de EX a leitura é a do endereço sequencial: a instrução não vale, e não é falta da
    -- cache (nenhuma repetição): vira bolha e o PC fica parado, para as memórias lerem o alvo.
    if_wait           <= if_in_sdram and (not i_ic_ready) and (not late_q) and (needs_word or tbl_fetch);

    o_tbl_word    <= (others => '0') when if_beyond = '1' else mem_word;
    o_tbl_ready   <= tbl_fetch and (not if_wait) and (not late_q);

    o_pc          <= if_pc;
    o_if_addr     <= port_addr(addr_st'range);
    o_if_rden     <= '1';
    o_instr_valid <= (not if_wait) and (not late_q) and (not partial);
    o_ic_sel      <= if_in_sdram;
    o_ic_inval    <= i_ic_inval;

end architecture rtl;
