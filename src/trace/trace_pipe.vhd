-- =============================================================================
-- Caminho dos dados do registro de trace (trace_pipe)
--
-- Leva, em paralelo ao pipeline, os dados de cada instrução de ID até WB: a palavra, o pc, os índices e os
-- valores dos registradores fonte, o pc seguinte pelo fluxo de EX, o endereço efetivo e o dado de store.
-- Tem um estágio por registrador de barreira (ID/EX, EX/MEM e MEM/WB) e usa as mesmas habilitações deles, então
-- o dado em o_wb é o da instrução que o registrador MEM/WB guarda. A validade da instrução não passa aqui:
-- ela é a do próprio pipeline (memwb_valid). O núcleo instancia esta entidade com rvfi_trace ou DBG_TRACE.
--
-- Três marcas acompanham os dados, porque o pipeline não as guarda:
--   1. trap: a instrução gerou uma exceção e foi descartada antes de chegar a WB. o_trap vale um único ciclo, o
--      ciclo em que os dados dela estão em o_wb. A exceção de EX viaja com os dados por EX/MEM e MEM/WB; a de MEM
--      descarta o registrador MEM/WB mesmo com o pipeline parado, então os dados dela vão para WB na hora.
--   2. intr: um trap tomado arma a marca, e a próxima instrução que sai de EX (retirada ou com exceção) a leva.
--   3. irq: uma interrupção descarta a instrução de EX, e a marca vai no lugar dela até WB; o_irq vale um único
--      ciclo, depois de todas as instruções mais antigas.
--
-- A marca debug segue o mesmo caminho, também nas bolhas, e chega a WB alinhada com as instruções: as mais antigas
-- que a entrada no modo de depuração ainda saem, e o que roda dentro dele fica marcado.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use work.config_pkg.all;
use work.pipeline_types.all;
use work.byte_mask_consts.all;
use work.trace_pkg.all;

entity trace_pipe is
    port (
        -- Sinal de clock principal do processador.
        i_clk         : in    std_logic;
        -- Sinal de reset ativo em '1', síncrono como o dos registradores de pipeline.
        i_rst         : in    std_logic;
        -- Habilitação do registrador ID/EX (a mesma dele).
        i_idex_en     : in    std_logic;
        -- Habilitação dos registradores EX/MEM e MEM/WB (a mesma deles).
        i_exmem_en    : in    std_logic;
        -- Palavra da instrução em ID.
        i_id_insn     : in    word_st;
        -- Endereço da instrução em ID.
        i_id_pc       : in    word_st;
        -- Índice do primeiro registrador fonte da instrução em ID.
        i_id_rs1_addr : in    reg_field_st;
        -- Índice do segundo registrador fonte da instrução em ID.
        i_id_rs2_addr : in    reg_field_st;
        -- A instrução em ID é uma micro-operação do Zcmp que não é a última.
        i_id_skip     : in    std_logic := '0';
        -- Valor de rs1 depois do adiantamento, na instrução em EX.
        i_ex_rs1_data : in    word_st;
        -- Valor de rs2 depois do adiantamento, na instrução em EX.
        i_ex_rs2_data : in    word_st;
        -- Endereço da instrução seguinte pelo fluxo de EX, na instrução em EX.
        i_ex_pc_next  : in    word_st;
        -- Endereço efetivo calculado em EX, na instrução em EX.
        i_ex_ea       : in    word_st;
        -- Dado alinhado de store, na instrução em EX.
        i_ex_wdata    : in    word_st;
        -- Máscara de bytes de store, na instrução em EX.
        i_ex_wmask    : in    byte_mask_st;
        -- Modo de privilégio da instrução em EX.
        i_ex_mode     : in    trace_mode_st := TRACE_MODE_MACHINE;
        -- O desvio ou o salto da instrução em EX é tomado.
        i_ex_taken    : in    std_logic := '0';
        -- A instrução em EX lê a memória de dados.
        i_ex_load     : in    std_logic := '0';
        -- A instrução em EX escreve a memória de dados.
        i_ex_store    : in    std_logic := '0';
        -- Os dois bits baixos do funct3 da instrução em EX.
        i_ex_mem_size : in    byte_offset_st := (others => '0');
        -- Resultado de EX.
        i_ex_result   : in    word_st := (others => '0');
        -- Causa do trap tomado neste ciclo em EX (exceção ou interrupção).
        i_ex_cause    : in    trace_cause_st := (others => '0');
        -- Valor da exceção de EX.
        i_ex_tval     : in    word_st := (others => '0');
        -- Pulso: o núcleo toma uma interrupção neste ciclo, no lugar da instrução em EX.
        i_ex_irq      : in    std_logic := '0';
        -- Causa da exceção de MEM.
        i_mem_cause   : in    trace_cause_st := (others => '0');
        -- Valor da exceção de MEM.
        i_mem_tval    : in    word_st := (others => '0');
        -- O hart está no modo de depuração, ou entra nele, neste ciclo de EX.
        i_ex_debug    : in    std_logic := '0';
        -- Pulso: a instrução em EX é retirada neste ciclo.
        i_ex_retire   : in    std_logic;
        -- Pulso: a instrução em EX gera uma exceção síncrona neste ciclo (uma interrupção não conta).
        i_ex_trap     : in    std_logic;
        -- Pulso: o núcleo toma um trap com tratador (exceção de EX ou de MEM, ou interrupção).
        i_trap_enter  : in    std_logic;
        -- Pulso: a instrução em MEM gera uma exceção neste ciclo e não segue para WB.
        i_mem_trap    : in    std_logic;
        -- Endereço do tratador da exceção de MEM, o pc seguinte da instrução que a gerou.
        i_trap_vector : in    word_st;
        -- Dados da instrução que está em WB.
        o_wb          : out   trace_wb_t;
        -- Pulso de um ciclo: os dados em o_wb são de uma instrução que gerou uma exceção.
        o_trap        : out   std_logic;
        -- Pulso de um ciclo: uma interrupção foi tomada; o_wb traz o pc, o modo e a causa dela.
        o_irq         : out   std_logic
    );
end entity trace_pipe;

architecture rtl of trace_pipe is

    -- Dados da instrução em EX, registrados em ID/EX.
    signal ex_q  : trace_wb_t := TRACE_WB_NONE;
    -- Dados da instrução em MEM, registrados em EX/MEM.
    signal mem_q : trace_wb_t := TRACE_WB_NONE;
    -- Dados da instrução em WB, registrados em MEM/WB.
    signal wb_q  : trace_wb_t := TRACE_WB_NONE;
    -- Um trap foi tomado e nenhuma instrução saiu de EX depois dele.
    signal intr_q     : std_logic := '0';
    -- A instrução em MEM gerou a exceção em EX.
    signal mem_trap_q : std_logic := '0';
    -- Pulso de exceção junto dos dados em WB.
    signal wb_trap_q  : std_logic := '0';
    -- A instrução em MEM é o lugar de uma interrupção.
    signal mem_irq_q  : std_logic := '0';
    -- Pulso de interrupção junto dos dados em WB.
    signal wb_irq_q   : std_logic := '0';

begin

    -- Marca da primeira instrução do tratador: o trap a arma, e a próxima instrução que sai de EX a consome.
    proc_intr : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_rst = '1' then
                intr_q <= '0';
            elsif i_trap_enter = '1' then
                intr_q <= '1';
            elsif i_ex_retire = '1' or i_ex_trap = '1' then
                intr_q <= '0';
            end if;
        end if;

    end process proc_intr;

    -- ID/EX: a palavra, o pc e os índices dos fontes.
    proc_idex : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_idex_en = '1' then
                ex_q.insn     <= i_id_insn;
                ex_q.pc_rdata <= i_id_pc;
                ex_q.rs1_addr <= i_id_rs1_addr;
                ex_q.rs2_addr <= i_id_rs2_addr;
                ex_q.skip     <= i_id_skip;
            end if;
        end if;

    end process proc_idex;

    -- EX/MEM: acrescenta o que EX calcula (operandos, pc seguinte, endereço e dado de store).
    proc_exmem : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_exmem_en = '1' then
                mem_q          <= ex_q;
                mem_q.rs1_rdata <= i_ex_rs1_data;
                mem_q.rs2_rdata <= i_ex_rs2_data;
                mem_q.pc_next   <= i_ex_pc_next;
                mem_q.mem_addr  <= i_ex_ea;
                mem_q.mem_wdata <= i_ex_wdata;
                mem_q.mem_wmask <= i_ex_wmask;
                mem_q.intr      <= intr_q;
                mem_q.mode      <= i_ex_mode;
                mem_q.taken     <= i_ex_taken;
                mem_q.is_load   <= i_ex_load;
                mem_q.is_store  <= i_ex_store;
                mem_q.mem_size  <= i_ex_mem_size;
                mem_q.result    <= i_ex_result;
                mem_q.cause     <= i_ex_cause;
                mem_q.tval      <= i_ex_tval;
                mem_q.debug     <= i_ex_debug;
            end if;
            if i_rst = '1' then
                mem_q.debug <= '0';
                mem_trap_q <= '0';
                mem_irq_q  <= '0';
            elsif i_exmem_en = '1' then
                mem_trap_q <= i_ex_trap;
                mem_irq_q  <= i_ex_irq;
            end if;
        end if;

    end process proc_exmem;

    -- MEM/WB: repassa. Na exceção de MEM os dados vão para WB mesmo com o pipeline parado, com o tratador como pc
    -- seguinte, e o pulso de exceção vale o ciclo em que chegam.
    proc_memwb : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_exmem_en = '1' or i_mem_trap = '1' then
                wb_q <= mem_q;
                if i_mem_trap = '1' then
                    wb_q.pc_next <= i_trap_vector;
                    wb_q.cause   <= i_mem_cause;
                    wb_q.tval    <= i_mem_tval;
                end if;
            end if;
            if i_rst = '1' then
                wb_q.debug <= '0';
                wb_trap_q <= '0';
                wb_irq_q  <= '0';
            else
                wb_trap_q <= i_mem_trap or (mem_trap_q and i_exmem_en);
                wb_irq_q  <= mem_irq_q and i_exmem_en;
            end if;
        end if;

    end process proc_memwb;

    o_wb   <= wb_q;
    o_trap <= wb_trap_q;
    o_irq  <= wb_irq_q;

end architecture rtl;
