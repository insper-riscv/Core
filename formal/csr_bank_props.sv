// Every CSR address is answered by at most one bank of csr_file.
// pr_claims (probe of dut.bank_claims): bit 0 machine mode, 1 Zicntr counters, 2 mcountinhibit, 3 Zihpm, 4 user mode, 5 PMP,
// 6 Smrnmi, 7 jvt (Zcmt).
module props (input clk);
  (* anyseq *) wire [11:0] addr;
  wire [7:0] pr_claims;

  csr_file dut (.i_nmi_take(1'b0), .i_mnret_take(1'b0), .i_clk(clk), .i_rst(1'b0), .i_commit(1'b0), .i_addr(addr), .i_op(3'b010), .i_wdata(32'h0),
    .i_src_zero(1'b1), .i_trap_take(1'b0), .i_trap_early(1'b0), .i_trap_cause(32'h0), .i_trap_pc(32'h0),
    .i_trap_tval(32'h0), .i_mret_take(1'b0), .i_retire(1'b0), .i_retire_cancel(1'b0), .i_retire_hold(1'b0),
    .i_events('0), .i_mtime(64'h0), .i_irq_software(1'b0), .i_irq_timer(1'b0), .i_irq_external(1'b0));

  always @(*) begin
    // Zero or one bit set.
    assert ((pr_claims & (pr_claims - 8'd1)) == 8'd0);
  end

`ifdef COVER
  genvar i;
  generate
    for (i = 0; i < 8; i = i + 1) begin : gen_claim
      always @(*) cover (pr_claims[i]);
    end
  endgenerate
  always @(*) cover (pr_claims == 8'd0);
`endif
endmodule
