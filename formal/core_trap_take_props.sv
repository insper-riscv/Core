// Properties of o_trap_take in the core with Zicsr, checked on the Verilog netlist that GHDL synthesizes from the VHDL.
// Whatever the memories and the instructions answer, the core handles every exception at mtvec, so o_trap stays low,
// and the cycle in which it takes an exception retires nothing: the instruction that raised it does not count
// and no instruction is retired on top of it. Two takes never come in consecutive cycles, because the pipeline is
// flushed by the first. The cover shows that a take is reachable.
module props (input clk);
  (* anyseq *) wire reset, sdram_ready, ic_ready, dc_done, irq_software, irq_timer, irq_external;
  (* anyseq *) wire [31:0] boot_memory_data, imem_data, imem_data2, dmem_rdata, sdram_rdata, ic_data;
  (* anyseq *) wire [2:0] hpm_ext_events;
  wire [31:0] if_addr, imem_addr2, dmem_addr, dmem_wdata, sdram_addr, sdram_wdata, trap_cause, trap_pc;
  wire [3:0] dmem_byteena, sdram_byteena;
  wire if_rden, imem_rden2, dmem_en, dmem_wren, dmem_rden, sdram_rden, sdram_wren, mem_advance, ic_sel, ic_inval;
  wire dc_flush, trap, trap_take, retire;

  core dut (.i_nmi(1'b0), .i_clk(clk), .i_rst(reset), .o_if_addr(if_addr), .o_if_rden(if_rden), .i_boot_memory_data(boot_memory_data),
    .i_imem_data(imem_data), .o_imem_addr2(imem_addr2), .o_imem_rden2(imem_rden2), .i_imem_data2(imem_data2),
    .o_dmem_addr(dmem_addr), .o_dmem_wdata(dmem_wdata), .i_dmem_rdata(dmem_rdata), .o_dmem_en(dmem_en), .o_dmem_wren(dmem_wren),
    .o_dmem_rden(dmem_rden), .o_dmem_byteena(dmem_byteena), .o_ext_addr(sdram_addr), .o_ext_wdata(sdram_wdata),
    .o_ext_byteena(sdram_byteena), .o_ext_rden(sdram_rden), .o_ext_wren(sdram_wren), .i_ext_rdata(sdram_rdata),
    .i_ext_ready(sdram_ready), .o_mem_advance(mem_advance), .i_ic_data(ic_data), .i_ic_ready(ic_ready),
    .o_ic_sel(ic_sel), .o_ic_inval(ic_inval), .o_dc_flush(dc_flush), .i_dc_done(dc_done), .o_trap(trap),
    .o_trap_cause(trap_cause), .o_trap_pc(trap_pc), .o_trap_take(trap_take), .o_retire(retire),
    .i_hpm_ext_events(hpm_ext_events), .i_irq_software(irq_software), .i_irq_timer(irq_timer),
    .i_irq_external(irq_external));

  // The registers have no initial value: the first clock is a reset, as on the board.
  initial assume (reset);

  reg p_take = 0;
  always @(posedge clk) p_take <= trap_take;

  always @(*) begin
`ifdef COVER
    cover (trap_take);
`else
    assert (!trap);
    assert (!(trap_take && retire));
`endif
  end

`ifndef COVER
  always @(posedge clk) assert (!(trap_take && p_take));
`endif
endmodule
