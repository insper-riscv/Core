// Every CSR address is answered by at most one bank of csr_file.
// pr_claims (probe of dut.bank_claims): bit 0 machine mode, 1 Zicntr counters, 2 mcountinhibit, 3 Zihpm.
module props (input clk);
  (* anyseq *) wire [11:0] addr;
  wire [3:0] pr_claims;

  csr_file dut (.i_clk(clk), .i_rst(1'b0), .i_commit(1'b0), .i_addr(addr), .i_op(3'b010), .i_wdata(32'h0),
    .i_src_zero(1'b1));

  always @(*) begin
    // Zero or one bit set.
    assert ((pr_claims & (pr_claims - 4'd1)) == 4'd0);
  end

`ifdef COVER
  genvar i;
  generate
    for (i = 0; i < 4; i = i + 1) begin : gen_claim
      always @(*) cover (pr_claims[i]);
    end
  endgenerate
  always @(*) cover (pr_claims == 4'd0);
`endif
endmodule
