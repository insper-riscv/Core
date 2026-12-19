// Properties of trap_unit with the user mode and the NMI: ECALL carries the cause of the mode, MRET, MNRET and WFI
// with TW are illegal in U, and the NMI beats everything on a valid, advancing instruction that is not FENCE.I.
module props (input clk);
  (* anyseq *) wire ex_valid, run, illegal, csr_illegal, priv_m, tw, nmi, irq_take, fetch_ok;
  (* anyseq *) wire [6:0] opcode;
  (* anyseq *) wire [2:0] funct3;
  (* anyseq *) wire [4:0] rd_idx, rs1_idx;
  (* anyseq *) wire [11:0] imm12;
  (* anyseq *) wire [31:0] irq_cause;
  wire take, mret_take, mnret_take, irq, o_nmi; wire [31:0] cause, tval;

  trap_unit dut (.i_trig_exec(1'b0), .i_trig_data(1'b0), .i_trig_exec_tval(32'h0), .i_trig_data_tval(32'h0),
                 .i_ex_valid(ex_valid), .i_run(run), .i_opcode(opcode), .i_funct3(funct3), .i_rd_idx(rd_idx),
    .i_rs1_idx(rs1_idx), .i_imm12(imm12), .i_ea(32'h0), .i_cf_taken(1'b0), .i_cf_target(32'h0),
    .i_csr_illegal(csr_illegal), .i_illegal(illegal), .i_irq_take(irq_take), .i_irq_cause(irq_cause),
    .i_fetch_ok(fetch_ok), .i_pc(32'h0), .i_priv_m(priv_m), .i_tw(tw), .i_nmi(nmi), .o_take(take),
    .o_mret_take(mret_take), .o_mnret_take(mnret_take), .o_irq(irq), .o_nmi(o_nmi), .o_cause(cause), .o_tval(tval));

  localparam SYSTEM = 7'b1110011;
  wire no_regs = funct3 == 3'b000 && rd_idx == 5'd0 && rs1_idx == 5'd0;
  wire sys = opcode == SYSTEM && no_regs;
  wire active = ex_valid && run;
  wire fence_i = opcode == 7'b0001111 && funct3 == 3'b001;
  wire nmi_go = nmi && active && !fence_i;
  wire int_go = (nmi || irq_take) && active && !fence_i;

  always @(*) assume (!illegal || opcode != SYSTEM);

  always @(*) begin
    assert (o_nmi == nmi_go);
    assert (irq == int_go);
    if (int_go) assert (take && !mret_take && !mnret_take);
    if (mret_take) assert (priv_m);
    if (mnret_take) assert (priv_m && sys && imm12 == 12'h702);
    if (active && !int_go && fetch_ok) begin
      if (sys && imm12 == 12'h000) assert (take && cause == (priv_m ? 32'd11 : 32'd8));
      if (sys && (imm12 == 12'h302 || imm12 == 12'h702) && !priv_m) assert (take && cause == 2);
      if (sys && imm12 == 12'h105) assert (take == (tw && !priv_m));
      if (sys && imm12 == 12'h702 && priv_m) assert (mnret_take && !take);
    end
    // A fetch the PMP denied is cause 1.
    if (active && !int_go && !fetch_ok) assert (take && cause == 1);
  end

`ifdef COVER
  always @(*) begin
    cover (take && cause == 8);
    cover (mnret_take);
    cover (o_nmi && sys && imm12 == 12'h000);
    cover (take && cause == 2 && sys && imm12 == 12'h105);
    cover (take && cause == 1);
  end
`endif
endmodule
