// Properties of stage_mem with a 14-bit physical address (variants narrow and narrow_faults of configs.yaml), on the
// netlist GHDL synthesizes as the core instantiates it. The address arrives in 32 bits and the memory ports carry 14:
//  1. an access above 2**14 raises no strobe on any memory port and does not stall, so the truncated address is never
//     reached;
//  2. an access inside the space drives the low 14 bits of the address;
//  3. with access faults, an aligned access above the space takes cause 5 (load) or 7 (store) with the whole address
//     in mtval; with -DNO_FAULTS it takes no access fault.
module props (input clk);
  (* anyseq *) wire valid, ready, flag_imem, flag_sdram, flag_main, flag_same, flag_ok_wr;
  (* anyseq *) wire we_dmem, re_dmem;
  (* anyseq *) wire [2:0] funct3;
  (* anyseq *) wire [3:0] byte_mask;
  (* anyseq *) wire [31:0] ea, store_data;
  wire en_dmem = we_dmem || re_dmem;
  wire imem_en, dmem_en, dmem_wr, dmem_rd, ext_rd, ext_wr, ext_wait, take;
  wire [31:0] cause, tval, dmem_wdata, ext_wdata;
  wire [13:0] dmem_addr, ext_addr, imem_addr;
  wire [3:0] dmem_be, ext_be;

  stage_mem dut (.i_pmp_wait(1'b0), .i_pmp_fault(1'b0), .i_pmp_tval(32'h0),
    .i_valid(valid), .i_alu_out(ea), .i_ea(ea), .i_flag_imem(flag_imem), .i_flag_sdram(flag_sdram),
    .i_flag_main(flag_main), .i_flag_same(flag_same), .i_flag_ok_wr(flag_ok_wr), .i_funct3(funct3),
    .i_store_data(store_data), .i_byte_mask(byte_mask), .i_we_dmem(we_dmem), .i_re_dmem(re_dmem), .i_en_dmem(en_dmem),
    .i_ext_ready(ready), .i_ext_error(1'b0), .o_imem_addr2(imem_addr), .o_imem_rden2(imem_en),
    .o_dmem_addr(dmem_addr), .o_dmem_wdata(dmem_wdata), .o_dmem_en(dmem_en), .o_dmem_wren(dmem_wr),
    .o_dmem_rden(dmem_rd), .o_dmem_byteena(dmem_be), .o_ext_addr(ext_addr), .o_ext_wdata(ext_wdata),
    .o_ext_byteena(ext_be), .o_ext_rden(ext_rd), .o_ext_wren(ext_wr), .o_ext_wait(ext_wait), .o_trap_take(take),
    .o_trap_cause(cause), .o_trap_tval(tval));

  always @(*) assume (!(we_dmem && re_dmem));
  always @(*) assume (flag_imem + flag_sdram <= 1);

  wire beyond = ea[31:14] != 18'h0;
  wire aligned = funct3 == 3'b000 || funct3 == 3'b100 || (funct3 == 3'b010 && ea[1:0] == 2'b00);
  wire pre_trap = we_dmem && !flag_ok_wr;
  wire strobe = imem_en || dmem_en || dmem_wr || dmem_rd || ext_rd || ext_wr;

  always @(*) begin
    if (beyond) assert (!strobe && !ext_wait);
    if (!beyond) assert (dmem_addr == ea[13:0] && ext_addr == ea[13:0] && imem_addr == ea[13:0]);
`ifdef NO_FAULTS
    assert (!(take && cause == 5));
    assert (!(take && cause == 7 && (flag_ok_wr || !we_dmem)));
`else
    if (valid && beyond && aligned && !pre_trap && re_dmem) assert (take && cause == 5 && tval == ea);
    if (valid && beyond && aligned && !pre_trap && we_dmem) assert (take && cause == 7 && tval == ea);
`endif
  end

`ifdef COVER
  always @(*) begin
    cover (valid && beyond && re_dmem && aligned);
    cover (valid && beyond && we_dmem && aligned);
    cover (!beyond && dmem_wr);
    cover (!beyond && ext_rd);
  end
`endif
endmodule
