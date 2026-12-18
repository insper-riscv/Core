// Properties of the access fault by external error of stage_mem, checked on the Verilog netlist GHDL synthesizes
// (stage_mem with the address check on and the classification registered, the way the core instantiates it), with
// the default map of the config_pkg and priv_access_faults on. The external port answers a transaction with ready and,
// when no slave takes the address, with error, and the slave never raises the error without the ready (the contract of
// the port, which lets the stage decide the fault from the error alone, with no ready in the path). Whatever the
// access is:
//  1. an access of a load or a store valid in MEM that leaves by the external port and ends with ready and error,
//     and that no earlier exception stopped, takes the exception in the same cycle with cause 5 (load) or 7 (store)
//     and mtval = effective address;
//  2. the exception is precise: the access was issued exactly once to the external port (read or write strobe), and
//     no other memory (BOOT_MEMORY, instruction, data) sees it;
//  3. the exception comes only with the error (and so with the ready), never on an access that does not use the
//     external port, on an instruction that is not valid, or on a bubble, and cause 5 comes only from the error;
//  4. an access that ends with ready and no error takes no exception, and the pipeline waits (o_ext_wait) while the
//     slave does not answer.
// With -DNO_FAULTS (priv_access_faults off) the error is ignored and the stage never raises cause 5.
module props (input clk);
  (* anyseq *) wire valid, ready, error, flag_imem, flag_sdram, flag_main, flag_same, flag_ok_wr;
  (* anyseq *) wire we_dmem, re_dmem;
  (* anyseq *) wire [2:0] funct3;
  (* anyseq *) wire [3:0] byte_mask;
  (* anyseq *) wire [31:0] ea, alu_out, store_data;
  wire en_dmem = we_dmem || re_dmem;
  wire imem_en, dmem_en, dmem_wr, dmem_rd, ext_rd, ext_wr, ext_wait, take;
  wire [31:0] cause, tval, dmem_addr, dmem_wdata, ext_addr, ext_wdata, imem_addr;
  wire [3:0] dmem_be, ext_be;

  stage_mem dut (.i_pmp_wait(1'b0), .i_pmp_fault(1'b0), .i_pmp_tval(32'h0), 
    .i_valid(valid), .i_alu_out(alu_out), .i_ea(ea), .i_flag_imem(flag_imem), .i_flag_sdram(flag_sdram),
    .i_flag_main(flag_main), .i_flag_same(flag_same), .i_flag_ok_wr(flag_ok_wr), .i_funct3(funct3),
    .i_store_data(store_data), .i_byte_mask(byte_mask), .i_we_dmem(we_dmem), .i_re_dmem(re_dmem), .i_en_dmem(en_dmem),
    .i_ext_ready(ready), .i_ext_error(error), .o_imem_addr2(imem_addr), .o_imem_rden2(imem_en),
    .o_dmem_addr(dmem_addr), .o_dmem_wdata(dmem_wdata), .o_dmem_en(dmem_en), .o_dmem_wren(dmem_wr), .o_dmem_rden(dmem_rd),
    .o_dmem_byteena(dmem_be), .o_ext_addr(ext_addr), .o_ext_wdata(ext_wdata), .o_ext_byteena(ext_be),
    .o_ext_rden(ext_rd), .o_ext_wren(ext_wr), .o_ext_wait(ext_wait), .o_trap_take(take), .o_trap_cause(cause),
    .o_trap_tval(tval));

  // A load or store never is both, and the classification is one of the three paths.
  always @(*) assume (!(we_dmem && re_dmem));
  always @(*) assume (flag_imem + flag_sdram <= 1);
  // The slave answers the error together with the ready.
  always @(*) assume (!error || ready);
  // Only the word-aligned and byte accesses reach the memory without the address exception, so the fault proof looks at
  // them (the address exception has its own proofs).
  wire aligned = funct3 == 3'b000 || funct3 == 3'b100 || (funct3 == 3'b010 && ea[1:0] == 2'b00);
  wire ext_access = valid && en_dmem && flag_sdram;
  // The stores the map refuses (flag_ok_wr low) trap before they reach the port.
  wire pre_trap = we_dmem && !flag_ok_wr;
  wire fault = ext_access && ready && error && aligned && !pre_trap;

`ifdef NO_FAULTS
  always @(*) begin
    assert (!(take && cause == 5));
    assert (!(take && cause == 7 && (flag_ok_wr || !we_dmem)));
  end
`else
  always @(*) begin
    // 1. The error ends the access with the fault of the access type, carrying the effective address.
    if (fault && re_dmem) assert (take && cause == 5 && tval == ea);
    if (fault && we_dmem) assert (take && cause == 7 && tval == ea);
    // 2. The access was issued once to the external port, and to no other memory.
    if (fault && re_dmem) assert (ext_rd && !ext_wr && !dmem_rd && !dmem_wr && !imem_en);
    if (fault && we_dmem) assert (ext_wr && !ext_rd && !dmem_rd && !dmem_wr && !imem_en);
    if (fault) assert (!ext_wait);
    // 3. The fault is only the error of an external access that completed.
    if (take && cause == 5) assert (valid && re_dmem && flag_sdram && ready && error);
    if (take && cause == 7 && flag_ok_wr) assert (valid && we_dmem && flag_sdram && ready && error);
    if (!valid) assert (!take);
    // 4. No error, no fault; no ready, no fault and the pipeline waits.
    if (ext_access && aligned && !pre_trap && ready && !error) assert (!take && !ext_wait);
    if (ext_access && aligned && !pre_trap && !ready) assert (!take && ext_wait);
    // An error on an access that does not use the external port is ignored.
    if (valid && en_dmem && !flag_sdram && aligned && !pre_trap) assert (!take);
  end
`endif

`ifdef COVER
  always @(*) begin
    cover (fault && re_dmem && take && cause == 5);
    cover (fault && we_dmem && take && cause == 7);
    cover (ext_access && aligned && ready && !error && !take);
    cover (ext_access && aligned && !ready && ext_wait);
    cover (valid && en_dmem && !flag_sdram && error && !take);
  end
`endif
endmodule
