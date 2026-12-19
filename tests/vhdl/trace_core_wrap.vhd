-- =============================================================================
-- Núcleo com o codificador de trace, para os testes (trace_core_wrap)
--
-- Instancia o núcleo e o codificador ligados pela RHTI e pela parada, e expõe as portas do núcleo mais o barramento de
-- registradores e o fluxo do codificador.
-- =============================================================================

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.config_pkg.all;
use work.utils_pkg.all;
use work.pipeline_types.all;
use work.decode_pkg.all;
use work.fwd_consts.all;
use work.mem_map_consts.all;
use work.trace_pkg.all;
use work.rhti_pkg.all;
use work.pmp_consts.all;

use work.trace_stream_pkg.all;

entity trace_core_wrap is
    generic (
        -- Liga o registro RVFI do núcleo.
        rvfi_trace : boolean := true
    );
    port (
        -- Porta i_clk do núcleo.
        i_clk : in    std_logic;
        -- Porta i_rst do núcleo.
        i_rst : in    std_logic;
        -- Porta o_if_addr do núcleo.
        o_if_addr : out   addr_st;
        -- Porta o_if_addr_nx do núcleo.
        o_if_addr_nx : out   addr_st;
        -- Porta o_if_rden do núcleo.
        o_if_rden : out   std_logic;
        -- Porta i_boot_memory_data do núcleo.
        i_boot_memory_data : in    word_st;
        -- Porta i_imem_data do núcleo.
        i_imem_data : in    word_st;
        -- Porta o_imem_addr2 do núcleo.
        o_imem_addr2 : out   addr_st;
        -- Porta o_imem_rden2 do núcleo.
        o_imem_rden2 : out   std_logic;
        -- Porta i_imem_data2 do núcleo.
        i_imem_data2 : in    word_st;
        -- Porta o_dmem_addr do núcleo.
        o_dmem_addr : out   addr_st;
        -- Porta o_dmem_wdata do núcleo.
        o_dmem_wdata : out   word_st;
        -- Porta i_dmem_rdata do núcleo.
        i_dmem_rdata : in    word_st;
        -- Porta o_dmem_en do núcleo.
        o_dmem_en : out   std_logic;
        -- Porta o_dmem_wren do núcleo.
        o_dmem_wren : out   std_logic;
        -- Porta o_dmem_rden do núcleo.
        o_dmem_rden : out   std_logic;
        -- Porta o_dmem_byteena do núcleo.
        o_dmem_byteena : out   byte_mask_st;
        -- Porta o_ext_addr do núcleo.
        o_ext_addr : out   addr_st;
        -- Porta o_ext_wdata do núcleo.
        o_ext_wdata : out   word_st;
        -- Porta o_ext_byteena do núcleo.
        o_ext_byteena : out   byte_mask_st;
        -- Porta o_ext_rden do núcleo.
        o_ext_rden : out   std_logic;
        -- Porta o_ext_wren do núcleo.
        o_ext_wren : out   std_logic;
        -- Porta o_ext_is_mem do núcleo.
        o_ext_is_mem : out   std_logic;
        -- Porta o_ex_ea do núcleo.
        o_ex_ea : out   addr_st;
        -- Porta o_ext_cross do núcleo.
        o_ext_cross : out   std_logic;
        -- Porta o_ext_store do núcleo.
        o_ext_store : out   std_logic;
        -- Porta i_ext_rdata do núcleo.
        i_ext_rdata : in    word_st := (others => '0');
        -- Porta i_ext_ready do núcleo.
        i_ext_ready : in    std_logic := '1';
        -- Porta i_ext_error do núcleo.
        i_ext_error : in    std_logic := '0';
        -- Porta o_mem_advance do núcleo.
        o_mem_advance : out   std_logic;
        -- Porta i_ic_data do núcleo.
        i_ic_data : in    word_st := (others => '0');
        -- Porta i_ic_ready do núcleo.
        i_ic_ready : in    std_logic := '1';
        -- Porta o_ic_sel do núcleo.
        o_ic_sel : out   std_logic;
        -- Porta o_ic_inval do núcleo.
        o_ic_inval : out   std_logic;
        -- Porta o_dc_flush do núcleo.
        o_dc_flush : out   std_logic;
        -- Porta i_dc_done do núcleo.
        i_dc_done : in    std_logic := '0';
        -- Porta o_trap do núcleo.
        o_trap : out   std_logic;
        -- Porta o_trap_cause do núcleo.
        o_trap_cause : out   word_st;
        -- Porta o_trap_pc do núcleo.
        o_trap_pc : out   word_st;
        -- Porta o_trap_take do núcleo.
        o_trap_take : out   std_logic;
        -- Porta o_retire do núcleo.
        o_retire : out   std_logic;
        -- Porta o_trace do núcleo.
        o_trace : out   trace_t;
        -- Porta i_hpm_ext_events do núcleo.
        i_hpm_ext_events : in    std_logic_vector(2 downto 0) := (others => '0');
        -- Porta i_irq_software do núcleo.
        i_irq_software : in    std_logic := '0';
        -- Porta i_mtime do núcleo.
        i_mtime : in    std_logic_vector(63 downto 0) := (others => '0');
        -- Porta i_irq_timer do núcleo.
        i_irq_timer : in    std_logic := '0';
        -- Porta i_irq_external do núcleo.
        i_irq_external : in    std_logic := '0';
        -- Porta i_nmi do núcleo.
        i_nmi : in    std_logic := '0';
        -- Endereço da palavra no bloco de registradores do codificador.
        i_te_address  : in    std_logic_vector(9 downto 0);
        -- Pulso de escrita no registrador.
        i_te_write    : in    std_logic;
        -- Dado de escrita.
        i_te_data_in  : in    word_st;
        -- Dado de leitura.
        o_te_data_out : out   word_st;
        -- Transferência do fluxo válida.
        o_te_valid    : out   std_logic;
        -- Última transferência do pacote.
        o_te_last     : out   std_logic;
        -- Bytes válidos menos um.
        o_te_bytes    : out   std_logic_vector(1 downto 0);
        -- Bytes do trace.
        o_te_data     : out   std_logic_vector(31 downto 0);
        -- O destino aceita a transferência.
        i_te_ready    : in    std_logic;
        -- O codificador pede a parada do hart.
        o_te_stall    : out   std_logic
    );
end entity trace_core_wrap;

architecture rtl of trace_core_wrap is

    -- Interface de instruções da RHTI.
    signal rhti : rhti_instr_t;
    -- Interface de dados da RHTI.
    signal rhti_data : rhti_data_t;
    -- Fluxo do codificador.
    signal stream : trace_stream_t;
    -- Parada pedida.
    signal stall : std_logic;

begin

    inst_core : entity work.core
        generic map (
            rvfi_trace => rvfi_trace
        )
        port map (
            i_clk => i_clk,
            i_rst => i_rst,
            o_if_addr => o_if_addr,
            o_if_addr_nx => o_if_addr_nx,
            o_if_rden => o_if_rden,
            i_boot_memory_data => i_boot_memory_data,
            i_imem_data => i_imem_data,
            o_imem_addr2 => o_imem_addr2,
            o_imem_rden2 => o_imem_rden2,
            i_imem_data2 => i_imem_data2,
            o_dmem_addr => o_dmem_addr,
            o_dmem_wdata => o_dmem_wdata,
            i_dmem_rdata => i_dmem_rdata,
            o_dmem_en => o_dmem_en,
            o_dmem_wren => o_dmem_wren,
            o_dmem_rden => o_dmem_rden,
            o_dmem_byteena => o_dmem_byteena,
            o_ext_addr => o_ext_addr,
            o_ext_wdata => o_ext_wdata,
            o_ext_byteena => o_ext_byteena,
            o_ext_rden => o_ext_rden,
            o_ext_wren => o_ext_wren,
            o_ext_is_mem => o_ext_is_mem,
            o_ex_ea => o_ex_ea,
            o_ext_cross => o_ext_cross,
            o_ext_store => o_ext_store,
            i_ext_rdata => i_ext_rdata,
            i_ext_ready => i_ext_ready,
            i_ext_error => i_ext_error,
            o_mem_advance => o_mem_advance,
            i_ic_data => i_ic_data,
            i_ic_ready => i_ic_ready,
            o_ic_sel => o_ic_sel,
            o_ic_inval => o_ic_inval,
            o_dc_flush => o_dc_flush,
            i_dc_done => i_dc_done,
            o_trap => o_trap,
            o_trap_cause => o_trap_cause,
            o_trap_pc => o_trap_pc,
            o_trap_take => o_trap_take,
            o_retire => o_retire,
            o_trace => o_trace,
            i_hpm_ext_events => i_hpm_ext_events,
            i_irq_software => i_irq_software,
            i_mtime => i_mtime,
            i_irq_timer => i_irq_timer,
            i_irq_external => i_irq_external,
            i_nmi => i_nmi,
            o_rhti        => rhti,
            o_rhti_data   => rhti_data,
            i_trace_stall => stall
        );

    inst_trace_encoder : entity work.trace_encoder
        port map (
            i_clk      => i_clk,
            i_rst      => i_rst,
            i_rhti     => rhti,
            i_rhti_data => rhti_data,
            i_address  => i_te_address,
            i_write    => i_te_write,
            i_data_in  => i_te_data_in,
            o_data_out => o_te_data_out,
            o_stream   => stream,
            i_ready    => i_te_ready,
            o_stall    => stall
        );

    o_te_valid <= stream.valid;
    o_te_last  <= stream.last;
    o_te_bytes <= stream.bytes;
    o_te_data  <= stream.data;
    o_te_stall <= stall;

end architecture rtl;
