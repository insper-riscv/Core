-- =============================================================================
-- Caminho dos dados do registro de trace (trace_pipe)
--
-- Leva, em paralelo ao pipeline, os dados de cada instrução de ID até WB: a palavra, o pc, os índices e os
-- valores dos registradores fonte, o pc seguinte pelo fluxo de EX, o endereço efetivo e o dado de store.
-- Tem um estágio por registrador de barreira (ID/EX, EX/MEM e MEM/WB) e usa as mesmas habilitações deles, então
-- o dado em o_wb é o da instrução que o registrador MEM/WB guarda. A validade da instrução não passa aqui:
-- ela é a do próprio pipeline (memwb_valid). O núcleo instancia esta entidade só com has_trace em true.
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
        -- Dados da instrução que está em WB.
        o_wb          : out   trace_wb_t
    );
end entity trace_pipe;

architecture rtl of trace_pipe is

    -- Dados da instrução em EX, registrados em ID/EX.
    signal ex_q  : trace_wb_t := TRACE_WB_NONE;
    -- Dados da instrução em MEM, registrados em EX/MEM.
    signal mem_q : trace_wb_t := TRACE_WB_NONE;
    -- Dados da instrução em WB, registrados em MEM/WB.
    signal wb_q  : trace_wb_t := TRACE_WB_NONE;

begin

    -- ID/EX: a palavra, o pc e os índices dos fontes.
    proc_idex : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_idex_en = '1' then
                ex_q.insn     <= i_id_insn;
                ex_q.pc_rdata <= i_id_pc;
                ex_q.rs1_addr <= i_id_rs1_addr;
                ex_q.rs2_addr <= i_id_rs2_addr;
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
            end if;
        end if;

    end process proc_exmem;

    -- MEM/WB: só repassa.
    proc_memwb : process (i_clk) is
    begin

        if rising_edge(i_clk) then
            if i_exmem_en = '1' then
                wb_q <= mem_q;
            end if;
        end if;

    end process proc_memwb;

    o_wb <= wb_q;

end architecture rtl;
