// Properties of csr_rnmi_bank: mnstatus.NMIE leaves reset clear, software can only set it, an NMI clears it and saves
// the PC, the cause and the mode, and MNRET sets it again.
module props (input clk);
  (* anyseq *) wire reset, we, nmi, mnret, priv_m;
  (* anyseq *) wire [11:0] addr;
  (* anyseq *) wire [31:0] wdata, pc;
  wire known, nmie, mnpp_m;
  wire [31:0] rdata, mnepc;

  csr_rnmi_bank dut (.i_clk(clk), .i_rst(reset), .i_addr(addr), .i_wdata(wdata), .i_we(we), .i_nmi_take(nmi),
    .i_pc(pc), .i_mnret_take(mnret), .i_priv_m(priv_m), .o_known(known), .o_rdata(rdata), .o_nmie(nmie),
    .o_mnpp_m(mnpp_m), .o_mnepc(mnepc));

  initial assume (reset);
  always @(*) assume ((nmi + mnret + we) <= 1);

  reg f_past = 0, p_reset = 1, p_nmi = 0, p_mnret = 0, p_nmie = 0, p_priv = 0;
  reg [31:0] p_pc = 0;
  always @(posedge clk) begin
    f_past <= 1;
    p_reset <= reset; p_nmi <= nmi; p_mnret <= mnret; p_nmie <= nmie; p_priv <= priv_m; p_pc <= pc;
  end

  always @(*) assert (known == (addr == 12'h740 || addr == 12'h741 || addr == 12'h742 || addr == 12'h744));

  always @(*) if (f_past) begin
    assert (mnepc[1:0] == 2'b00);
    if (p_reset) assert (!nmie);
    if (!p_reset && p_nmi) assert (!nmie && mnpp_m == p_priv && mnepc == {p_pc[31:2], 2'b00});
    if (!p_reset && p_nmi && addr == 12'h742) assert (rdata == 32'h80000000);
    if (!p_reset && p_mnret) assert (nmie);
    if (!p_reset && !p_nmi && p_nmie) assert (nmie);
    if (addr == 12'h744) assert ((rdata & ~32'h00001808) == 32'h0 && rdata[3] == nmie);
  end

`ifdef COVER
  always @(*) begin
    cover (f_past && !p_reset && p_nmi);
    cover (f_past && nmie && !p_nmie && !p_mnret);
  end
`endif
endmodule
