-- =============================================================================
-- Registrador de estágio MEM/WB do pipeline RV32IM de 5 estágios
--
-- Captura, na borda de subida de i_clk, os metadados e resultados que saem do
-- estágio MEM (PC + 4, resultado da ULA, endereço de rd e sinais de controle de
-- write-back), disponibilizando-os ao estágio WB no ciclo seguinte.
--
-- Com i_rst ou i_flush em '1' só os bits de controle voltam a zero (validade,
-- rd, habilitadores de escrita e seletores); o resultado da ULA não é limpo, pois
-- o estágio WB e o adiantamento só o usam sob o_valid e o_we_ok.
--
-- Observação sobre a leitura da memória de dados:
--   A palavra lida da memória chega diretamente no ciclo WB (leitura síncrona
--   com 1 ciclo de latência), sendo alinhada e estendida pelo ExtenderRAM com
--   base em o_ext_dmem_op e nos bits menos significativos o_alu_out(1 downto 0)
--   registrados aqui.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.byte_mask_consts.all;
use work.ext_dmem_consts.all;
use work.mem_map_consts.all;

entity reg_mem_wb is
    port (
        -- Sinal de clock.
        i_clk        : in    std_logic;
        -- Sinal de reset síncrono ativo em '1'.
        i_rst        : in    std_logic;
        -- Habilita a atualização do registrador MEM/WB ('1' = avança, '0' = congela).
        i_en         : in    std_logic;
        -- Limpa o registrador injetando bolha ('1' = flush quando o estágio MEM aguarda a memória de dados).
        i_flush      : in    std_logic;
        -- Validade da instrução vinda do estágio MEM.
        i_valid      : in    std_logic;
        -- Resultado calculado no estágio EX (palavra completa para WB e bits [1:0] para o ExtenderRAM).
        i_alu_out    : in    word_st;
        -- Endereço do registrador destino rd.
        i_rd         : in    reg_st;
        -- Habilita escrita no banco de registradores no estágio WB.
        i_we_reg     : in    std_logic;
        -- Modo de extensão de leitura da memória de dados para o ExtenderRAM.
        i_ext_dmem_op : in    ext_dmem_op_st;
        -- Seletor da fonte de escrita no estágio WB.
        i_wb_sel     : in    wb_sel_st;
        -- Validade da instrução registrada no estágio WB.
        o_valid      : out   std_logic;
        -- Resultado do estágio EX registrado para o estágio WB.
        o_alu_out    : out   word_st;
        -- Endereço de rd registrado para o estágio WB (banco de registradores e Forwarding Unit).
        o_rd         : out   reg_st;
        -- Habilitação de escrita no banco de registradores registrada para o estágio WB.
        o_we_reg     : out   std_logic;
        -- A instrução é válida e escreve em registrador (registrada, para a seleção do adiantamento).
        o_we_ok      : out   std_logic;
        -- Modo de extensão de leitura da memória de dados registrado para o estágio WB.
        o_ext_dmem_op : out   ext_dmem_op_st;
        -- Seletor de write-back registrado para o estágio WB.
        o_wb_sel     : out   wb_sel_st;
        -- O endereço do load registrado pertence à memória de instruções (decodificado na entrada do registrador).
        o_is_imem    : out   std_logic;
        -- O endereço do load registrado pertence à janela externa de SDRAM (decodificado na entrada).
        o_is_sdram   : out   std_logic;
        -- O load registrado cruza a palavra e usa a primeira palavra retida (decodificado na entrada).
        o_is_cross   : out   std_logic;
        -- O endereço do load registrado passa de ADDR_BITS (decodificado na entrada).
        o_is_beyond  : out   std_logic;
        -- Posição do dado dentro da palavra entregue ao extensor (zero no load que cruza), decodificada na entrada.
        o_ext_off    : out   byte_offset_st;
        -- Deslocamento do load que cruza, um bit por byte (bit 0 um byte, bit 2 três bytes), decodificado na entrada.
        o_cross_sel  : out   std_logic_vector(2 downto 0)
    );
end entity reg_mem_wb;

architecture rtl of reg_mem_wb is

    -- Bit de validade armazenado no registrador MEM/WB.
    signal r_valid      : std_logic    := '0';
    -- Resultado do estágio EX armazenado.
    signal r_alu_out    : word_st       := (others => '0');
    -- Endereço de rd armazenado.
    signal r_rd         : reg_st  := (others => '0');
    -- Habilitação de escrita em registrador armazenada.
    signal r_we_reg     : std_logic    := '0';
    -- Validade e escrita em registrador armazenadas juntas.
    signal r_we_ok      : std_logic    := '0';
    -- Modo de extensão da memória de dados armazenado.
    signal r_ext_dmem_op : ext_dmem_op_st := (others => '0');
    -- Seletor de write-back armazenado.
    signal r_wb_sel     : wb_sel_st     := (others => '0');
    -- Endereço na memória de instruções armazenado.
    signal r_is_imem    : std_logic    := '0';
    -- Endereço na janela de SDRAM armazenado.
    signal r_is_sdram   : std_logic    := '0';
    -- Load com cruzamento de palavra armazenado.
    signal r_is_cross   : std_logic    := '0';
    -- Endereço acima de ADDR_BITS armazenado.
    signal r_is_beyond  : std_logic    := '0';
    -- Entrada: o endereço de i_alu_out passa de ADDR_BITS.
    signal in_is_beyond : std_logic;
    -- Entrada: o endereço de i_alu_out pertence à memória de instruções (bits [31:15] em '0').
    signal in_is_imem   : std_logic;
    -- Entrada: o endereço de i_alu_out pertence à janela de SDRAM (bit 31 ou bit 30 em '1').
    signal in_is_sdram  : std_logic;
    -- Entrada: o load cruza a palavra (LW fora de alinhamento ou meia-palavra no byte 3).
    signal in_is_cross  : std_logic;
    -- Posição do dado dentro da palavra armazenada.
    signal r_ext_off    : byte_offset_st := (others => '0');
    -- Deslocamento do load que cruza armazenado, um bit por byte.
    signal r_cross_sel  : std_logic_vector(2 downto 0) := (others => '0');
    -- Entrada: posição do dado dentro da palavra (zero no load que cruza).
    signal in_ext_off   : byte_offset_st;
    -- Entrada: deslocamento do load que cruza, um bit por byte.
    signal in_cross_sel : std_logic_vector(2 downto 0);

begin

    -- A região sai da comparação do endereço com os limites constantes do mapa.
    in_is_imem  <= '1' when is_direct_imem_addr(unsigned(i_alu_out)) else '0';
    in_is_sdram <= '1' when is_external_addr(unsigned(i_alu_out)) else '0';
    in_is_beyond <= '1' when is_beyond_addr(unsigned(i_alu_out)) else '0';
    in_is_cross <= '1' when ((i_ext_dmem_op = EXT_DMEM_LW and i_alu_out(1 downto 0) /= BYTE_OFFSET_0) or
                                ((i_ext_dmem_op = EXT_DMEM_LH or i_ext_dmem_op = EXT_DMEM_LHU) and
                                    i_alu_out(1 downto 0) = BYTE_OFFSET_3)) else
                   '0';

    -- O estágio WB recebe a posição e o deslocamento já decodificados, para o endereço registrado não passar por
    -- um seletor de dois bits com fanout alto antes do extensor.
    in_ext_off      <= BYTE_OFFSET_0 when in_is_cross = '1' else i_alu_out(1 downto 0);
    in_cross_sel(0) <= in_is_cross when i_alu_out(1 downto 0) = BYTE_OFFSET_1 else '0';
    in_cross_sel(1) <= in_is_cross when i_alu_out(1 downto 0) = BYTE_OFFSET_2 else '0';
    in_cross_sel(2) <= in_is_cross when i_alu_out(1 downto 0) = BYTE_OFFSET_3 else '0';

    proc_reg_mem_wb_ctrl_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' or i_flush = '1' then
                r_valid      <= '0';
                r_rd         <= (others => '0');
                r_we_reg     <= '0';
                r_we_ok      <= '0';
                r_ext_dmem_op <= (others => '0');
                r_wb_sel     <= (others => '0');
                r_is_imem    <= '0';
                r_is_sdram   <= '0';
                r_is_cross   <= '0';
                r_is_beyond  <= '0';
                r_ext_off    <= (others => '0');
                r_cross_sel  <= (others => '0');
            elsif i_en = '1' then
                r_valid      <= i_valid;
                r_rd         <= i_rd;
                r_we_reg     <= i_we_reg;
                r_we_ok      <= i_we_reg and i_valid;
                r_ext_dmem_op <= i_ext_dmem_op;
                r_wb_sel     <= i_wb_sel;
                r_is_imem    <= in_is_imem;
                r_is_sdram   <= in_is_sdram;
                r_is_cross   <= in_is_cross;
                r_is_beyond  <= in_is_beyond;
                r_ext_off    <= in_ext_off;
                r_cross_sel  <= in_cross_sel;
            end if;
        end if;

    end process proc_reg_mem_wb_ctrl_proc;

    proc_reg_mem_wb_data_proc : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_en = '1' then
                r_alu_out <= i_alu_out;
            end if;
        end if;

    end process proc_reg_mem_wb_data_proc;

    o_valid      <= r_valid;
    o_alu_out    <= r_alu_out;
    o_rd         <= r_rd;
    o_we_reg     <= r_we_reg;
    o_we_ok      <= r_we_ok;
    o_ext_dmem_op <= r_ext_dmem_op;
    o_wb_sel     <= r_wb_sel;
    o_is_imem    <= r_is_imem;
    o_is_sdram   <= r_is_sdram;
    o_is_cross   <= r_is_cross;
    o_is_beyond  <= r_is_beyond;
    o_ext_off    <= r_ext_off;
    o_cross_sel  <= r_cross_sel;

end architecture rtl;
