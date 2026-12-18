-- =============================================================================
-- Estágio MEM (Memory Access) do Pipeline RV32
--
-- Decodifica o endereço efetivo calculado no estágio EX (i_alu_out) usando as
-- constantes centralizadas em mem_map_consts e roteia os sinais de leitura,
-- escrita e máscara de bytes para os três caminhos de memória de dados.
-- Antes de rotear, confere o endereço efetivo original (i_ea) do load ou store:
-- um acesso desalinhado que o hardware não executa, ou um store à BOOT_MEMORY ou
-- à memória de instruções, gera a exceção de endereço (o_trap_take) já neste estágio, e nenhum
-- acesso à memória é emitido:
--   1. Segunda porta de instruções (BOOT_MEMORY, e memória de instruções fora do barramento):
--      leitura de constantes e inicialização da seção .data no boot.
--   2. Memória de dados direta (fora do barramento): leitura e escrita síncrona
--      de 1 ciclo de latência.
--   3. Porta externa (as memórias de instruções e de dados no barramento, e todo endereço fora das
--      três regiões): leitura e escrita com handshake de latência variável
--      (i_ext_ready / o_ext_wait).
-- Quando a porta externa conclui o acesso com i_ext_error em '1' (endereço que
-- nenhum escravo atende), o estágio gera a falha de acesso de load (causa 5) ou
-- de store (causa 7), com o endereço efetivo em o_trap_tval, pelo mesmo caminho
-- da exceção de endereço; o acesso com erro não tem efeito no processador. O erro
-- decide a falha sozinho, sem consultar i_ext_ready, porque o escravo só o levanta
-- junto do ready; assim o ready, que depende do endereço que a própria falha
-- muda, não volta a entrar na decisão.
-- A conferência da PMP é feita pelo core, sobre o endereço apresentado neste estágio: com i_pmp_wait em '1' o
-- acesso espera por ela e nada é emitido, e com i_pmp_fault em '1' o estágio gera a falha de acesso de load ou de
-- store, com o endereço da palavra negada (i_pmp_tval) em o_trap_tval.
-- Um endereço acima de ADDR_BITS não emite acesso a memória nenhuma, para não alcançar o endereço cortado. Com
-- PRIV_ACCESS_FAULTS ele gera a falha de acesso de load ou de store; sem, o store é descartado e o load lê zero
-- (o estágio WB zera o dado).
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.mem_map_consts.all;
use work.opcode_consts.all;
use work.trap_consts.all;

entity stage_mem is
    generic (
        -- Confere o endereço efetivo do load ou store (exceção em MEM); '0' deixa essa conferência para o estágio EX.
        check_ea         : boolean := true;
        -- A classificação do endereço efetivo (memória de instruções, SDRAM, memória principal, mesma região) vem
        -- registrada do EX/MEM pelas portas i_flag_*, em vez de ser decodificada do endereço neste estágio.
        flags_registered : boolean := false;
        -- A exceção de endereço do acesso parte de três bits decididos e registrados no EX/MEM (portas i_flag_xlast,
        -- i_flag_unal e i_flag_stf), em vez de sair do trap_unit deste estágio; vale com check_ea e flags_registered.
        ea_ok_registered : boolean := false
    );
    port (
        -- Bit de validade da instrução no estágio MEM.
        i_valid        : in    std_logic;
        -- Endereço apresentado às memórias neste ciclo (o efetivo, ou o da segunda palavra de um acesso que cruza).
        i_alu_out      : in    word_st;
        -- Endereço efetivo original do load ou store, vindo do registrador EX/MEM.
        i_ea           : in    word_st;
        -- O endereço efetivo é atendido pela porta direta de dados da BOOT_MEMORY e da memória de instruções (com
        -- flags_registered).
        i_flag_imem    : in    std_logic := '0';
        -- O endereço efetivo sai pela porta externa, o barramento (com flags_registered).
        i_flag_sdram   : in    std_logic := '0';
        -- O endereço efetivo está na memória principal (com flags_registered).
        i_flag_main    : in    std_logic := '0';
        -- As duas palavras de um acesso que cruza ficam na mesma região (com flags_registered).
        i_flag_same    : in    std_logic := '0';
        -- O endereço efetivo aceita escrita no mapa do núcleo (com PRIV_ACCESS_FAULTS).
        i_flag_ok_wr   : in    std_logic := '1';
        -- O acesso que cruza a palavra é exceção de endereço na última palavra da região da memória principal (com
        -- ea_ok_registered).
        i_flag_xlast   : in    std_logic := '0';
        -- O acesso desalinhado é exceção de endereço fora da memória principal (com ea_ok_registered).
        i_flag_unal    : in    std_logic := '0';
        -- O store é exceção de endereço se a região não aceitar escrita (com ea_ok_registered).
        i_flag_stf     : in    std_logic := '0';
        -- Campo funct3 do load ou store, vindo do registrador EX/MEM.
        i_funct3       : in    funct3_st;
        -- Dado alinhado para escrita em memória vindo do registrador EX/MEM.
        i_store_data   : in    word_st;
        -- Máscara de habilitação de bytes vinda do registrador EX/MEM.
        i_byte_mask    : in    byte_mask_st;
        -- Habilitação de escrita na memória vinda do registrador EX/MEM.
        i_we_dmem      : in    std_logic;
        -- Habilitação de leitura na memória vinda do registrador EX/MEM.
        i_re_dmem      : in    std_logic;
        -- Habilitação geral de acesso à memória vinda do registrador EX/MEM.
        i_en_dmem      : in    std_logic;
        -- Sinaliza que o escravo externo concluiu a transação atual.
        i_ext_ready    : in    std_logic;
        -- A porta externa concluiu a transação atual com erro: nenhum escravo atende o endereço; só vale junto de
        -- i_ext_ready (o escravo não o levanta sem o ready), e é só ele que decide a falha de acesso.
        i_ext_error    : in    std_logic := '0';
        -- O acesso espera a conferência da PMP: nada é emitido neste ciclo.
        i_pmp_wait     : in    std_logic := '0';
        -- A PMP negou o acesso apresentado neste ciclo.
        i_pmp_fault    : in    std_logic := '0';
        -- Endereço da palavra que a PMP negou (o mtval da falha).
        i_pmp_tval     : in    word_st   := (others => '0');
        -- Há exceção de endereço do acesso, que não depende da conferência da PMP.
        o_ea_trap      : out   std_logic;
        -- Endereço de leitura enviado à segunda porta da memória de instruções.
        o_imem_addr2   : out   addr_st;
        -- Habilitação de leitura enviada à segunda porta da memória de instruções.
        o_imem_rden2   : out   std_logic;
        -- Endereço de acesso enviado à memória de dados interna.
        o_dmem_addr    : out   addr_st;
        -- Dado de escrita enviado à memória de dados interna.
        o_dmem_wdata   : out   word_st;
        -- Habilitação geral enviada à memória de dados interna.
        o_dmem_en      : out   std_logic;
        -- Habilitação de escrita enviada à memória de dados interna.
        o_dmem_wren    : out   std_logic;
        -- Habilitação de leitura enviada à memória de dados interna.
        o_dmem_rden    : out   std_logic;
        -- Máscara de bytes enviada à memória de dados interna.
        o_dmem_byteena : out   byte_mask_st;
        -- Endereço de acesso enviado à porta externa.
        o_ext_addr     : out   addr_st;
        -- Dado de escrita enviado à porta externa.
        o_ext_wdata    : out   word_st;
        -- Máscara de bytes enviada à porta externa.
        o_ext_byteena  : out   byte_mask_st;
        -- Habilitação de leitura enviada à porta externa.
        o_ext_rden     : out   std_logic;
        -- Habilitação de escrita enviada à porta externa.
        o_ext_wren     : out   std_logic;
        -- Indica que o estágio MEM aguarda conclusão de acesso na porta externa.
        o_ext_wait     : out   std_logic;
        -- Exceção do load ou store em MEM, de endereço ou de falha de acesso ('1' = tomar o trap neste ciclo).
        o_trap_take    : out   std_logic;
        -- Código mcause da exceção (4 e 6 desalinhado de load e store, 5 e 7 falha de acesso de load e store).
        o_trap_cause   : out   word_st;
        -- Valor de mtval da exceção (o endereço efetivo).
        o_trap_tval    : out   word_st
    );
end entity stage_mem;

architecture rtl of stage_mem is

    -- Indica que o endereço acessado é atendido pela porta direta da BOOT_MEMORY e da memória de instruções.
    signal is_imem_data     : std_logic;
    -- Indica que o endereço acessado sai pela porta externa (barramento).
    signal is_sdram         : std_logic;
    -- Indica que o endereço acessado pertence à memória de dados direta.
    signal is_dmem_internal : std_logic;
    -- Indica transação válida endereçada à porta externa.
    signal sdram_access     : std_logic;
    -- Opcode do acesso em MEM (LOAD, STORE ou zero), reconstruído dos sinais de leitura e escrita.
    signal mem_opcode       : opcode_st;
    -- Exceção de endereço do acesso, composta dos bits registrados no EX/MEM e da região (com ea_ok_registered).
    signal ea_trap_reg      : std_logic;
    -- Exceção de endereço decidida pelo trap_unit deste estágio; com a decisão registrada no EX/MEM só a causa e o
    -- mtval dela são usados.
    signal trap_take_unit   : std_logic;
    -- Exceção de endereço do acesso em MEM, antes de qualquer acesso à memória.
    signal trap_take_int    : std_logic;
    -- Causa da exceção de endereço do acesso em MEM.
    signal trap_cause_int   : word_st;
    -- Valor de mtval da exceção de endereço do acesso em MEM.
    signal trap_tval_int    : word_st;
    -- A porta externa concluiu o acesso em MEM com erro: falha de acesso de load ou de store.
    signal ext_fault        : std_logic;
    -- A PMP negou o acesso em MEM, que não tem exceção de endereço.
    signal pmp_fault        : std_logic;
    -- O endereço apresentado neste ciclo passa de ADDR_BITS bits.
    signal beyond           : std_logic;
    -- O acesso em MEM passa de ADDR_BITS e há falhas de acesso: falha de acesso de load ou de store.
    signal range_fault      : std_logic;
    -- Falha de acesso de load ou de store, da porta externa ou do endereço acima de ADDR_BITS.
    signal access_fault     : std_logic;
    -- Validade do acesso em MEM descontada a exceção e o endereço acima de ADDR_BITS: só esse acesso chega às memórias.
    signal access_valid     : std_logic;

begin

    mem_opcode <= OPCODE_LOAD when i_re_dmem = '1' else
                  OPCODE_STORE when i_we_dmem = '1' else
                  (others => '0');

    inst_ea_trap : entity work.trap_unit
        generic map (
            check_ea          => check_ea,
            ea_flags_external => flags_registered
        )
        port map (
            i_ea_main        => i_flag_main,
            i_ea_same_region => i_flag_same,
            i_ea_wr_ok       => i_flag_ok_wr,
            i_ex_valid       => i_valid,
            i_run            => '1',
            i_opcode         => mem_opcode,
            i_funct3         => i_funct3,
            i_rd_idx         => REG_ZERO,
            i_rs1_idx        => REG_ZERO,
            i_imm12          => (others => '0'),
            i_ea             => i_ea,
            i_cf_taken       => '0',
            i_cf_target      => (others => '0'),
            i_csr_illegal    => '0',
            i_illegal        => '0',
            o_take           => trap_take_unit,
            o_mret_take      => open,
            o_cause          => trap_cause_int,
            o_tval           => trap_tval_int
        );

    -- Com a decisão parcial registrada no EX/MEM, a exceção de endereço sai de um único nível de lógica sobre bits
    -- registrados, sem decodificar o funct3, os controles e o desalinhamento no caminho da escrita das memórias.
    gen_ea_registered : if (ea_ok_registered and flags_registered and check_ea) generate
        gen_last : if ISA_ZICCLSM generate
            ea_trap_reg <= (i_flag_main and (not i_flag_same) and i_flag_xlast) or
                           ((not i_flag_main) and i_flag_unal) or ((not i_flag_ok_wr) and i_flag_stf);
        end generate gen_last;

        gen_no_last : if not ISA_ZICCLSM generate
            ea_trap_reg <= (i_flag_main and i_flag_xlast) or
                           ((not i_flag_main) and i_flag_unal) or ((not i_flag_ok_wr) and i_flag_stf);
        end generate gen_no_last;

        trap_take_int <= i_valid and ea_trap_reg;
    end generate gen_ea_registered;

    gen_ea_decoded : if not (ea_ok_registered and flags_registered and check_ea) generate
        trap_take_int <= trap_take_unit;
    end generate gen_ea_decoded;

    beyond       <= '1' when is_beyond_addr(unsigned(i_alu_out)) else '0';
    pmp_fault    <= i_valid and (not trap_take_int) and i_pmp_fault;
    access_valid <= i_valid and (not trap_take_int) and (not beyond) and (not i_pmp_wait) and (not pmp_fault);
    o_ea_trap    <= trap_take_int;

    range_fault <= i_valid and (not trap_take_int) and (i_re_dmem or i_we_dmem) and beyond and (not i_pmp_wait)
                   when (PRIV_ACCESS_FAULTS and check_ea) else '0';

    -- A resposta de erro da porta externa conclui o acesso que foi emitido neste ciclo e gera a falha de acesso de
    -- load (causa 5) ou de store (causa 7), com o endereço efetivo em mtval. O escravo só levanta o erro junto do
    -- ready, então o erro basta para decidir a falha, e o ready, que o endereço de MEM atravessa, fica fora do
    -- caminho da exceção. O erro só existe com falhas de acesso e com a checagem de endereço neste estágio (CSRs); o
    -- acesso emitido já passou da exceção de endereço (access_valid), então as duas não se somam.
    ext_fault <= sdram_access and i_ext_error
                 when (PRIV_ACCESS_FAULTS and check_ea) else '0';

    access_fault <= ext_fault or range_fault or pmp_fault;

    o_trap_take  <= trap_take_int or access_fault;
    o_trap_cause <= CAUSE_STORE_FAULT when (access_fault = '1' and mem_opcode = OPCODE_STORE) else
                    CAUSE_LOAD_FAULT when access_fault = '1' else
                    trap_cause_int;
    o_trap_tval  <= i_pmp_tval when pmp_fault = '1' else
                    i_ea when access_fault = '1' else
                    trap_tval_int;

    -- A região sai da comparação do endereço com os limites constantes do mapa.
    is_imem_data     <= i_flag_imem when flags_registered else
                        '1' when is_direct_imem_addr(unsigned(i_alu_out)) else
                        '0';
    is_sdram         <= i_flag_sdram when flags_registered else
                        '1' when is_external_addr(unsigned(i_alu_out)) else
                        '0';
    is_dmem_internal <= (not is_imem_data) and (not is_sdram);

    o_imem_addr2 <= i_alu_out(addr_st'range);
    o_imem_rden2 <= i_re_dmem and access_valid and is_imem_data;

    o_dmem_addr    <= i_alu_out(addr_st'range);
    o_dmem_wdata   <= i_store_data;
    o_dmem_en      <= i_en_dmem and access_valid and is_dmem_internal;
    o_dmem_wren    <= i_we_dmem and access_valid and is_dmem_internal;
    o_dmem_rden    <= i_re_dmem and access_valid and is_dmem_internal;
    o_dmem_byteena <= i_byte_mask;

    sdram_access  <= access_valid and i_en_dmem and is_sdram;
    o_ext_wait    <= sdram_access and (not i_ext_ready);
    o_ext_addr    <= i_alu_out(addr_st'range);
    o_ext_wdata   <= i_store_data;
    o_ext_byteena <= i_byte_mask;
    o_ext_wren    <= i_we_dmem and sdram_access;
    o_ext_rden    <= i_re_dmem and sdram_access;

end architecture rtl;
