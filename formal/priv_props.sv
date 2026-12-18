// Properties of csr_umode_bank: reset in M, a trap goes to M saving the mode in MPP, MRET returns to MPP and clears
// MPRV on the way down, MPP only holds M or U, and U mode is denied every CSR above the user level and every counter
// mcounteren does not release.
module props (input clk);
  (* anyseq *) wire reset, we, trap, mret, nmi, mnret, mnpp_m, nmie;
  (* anyseq *) wire [11:0] addr;
  (* anyseq *) wire [31:0] wdata;
  wire known, priv_m, data_priv_m, tw, denied;
  wire [31:0] rdata, mstatus;

  csr_umode_bank dut (.i_clk(clk), .i_rst(reset), .i_addr(addr), .i_wdata(wdata), .i_we(we), .i_trap_take(trap),
    .i_mret_take(mret), .i_nmi_take(nmi), .i_mnret_take(mnret), .i_mnpp_m(mnpp_m), .i_nmie(nmie), .o_known(known),
    .o_rdata(rdata), .o_priv_m(priv_m), .o_data_priv_m(data_priv_m), .o_tw(tw), .o_mstatus(mstatus),
    .o_denied(denied));

  initial assume (reset);
  // MRET and MNRET only execute in M, and one event at a time.
  always @(*) assume (!(mret || mnret) || priv_m);
  always @(*) assume ((trap + mret + nmi + mnret + we) <= 1);

  reg f_past = 0;
  reg p_reset = 1, p_trap = 0, p_mret = 0, p_nmi = 0, p_mnret = 0, p_mnpp = 0, p_priv = 1;
  reg [31:0] p_mstatus = 0;
  always @(posedge clk) begin
    f_past <= 1;
    p_reset <= reset; p_trap <= trap; p_mret <= mret; p_nmi <= nmi; p_mnret <= mnret; p_mnpp <= mnpp_m;
    p_priv <= priv_m; p_mstatus <= mstatus;
  end

  wire mpp_m = mstatus[12:11] == 2'b11;
  wire mprv = mstatus[17];

  always @(*) if (f_past) begin
    assert (mstatus[12] == mstatus[11]);
    assert ((mstatus & ~32'h00221800) == 32'h0);
    assert (data_priv_m == ((mprv && nmie) ? mpp_m : priv_m));
    assert (tw == mstatus[21]);
    if (p_reset) assert (priv_m && !mpp_m && !mprv && !tw);
    if (!p_reset && p_trap) assert (priv_m && mpp_m == p_priv);
    if (!p_reset && p_nmi) assert (priv_m && mstatus == p_mstatus);
    if (!p_reset && p_mret) assert (priv_m == (p_mstatus[12:11] == 2'b11) && !mpp_m && (priv_m || !mprv));
    if (!p_reset && p_mnret) assert (priv_m == p_mnpp && (priv_m || !mprv));
    // The mode only changes through one of those events.
    if (!p_reset && !p_trap && !p_nmi && !p_mret && !p_mnret) assert (priv_m == p_priv);
    if (priv_m) assert (!denied);
    if (!priv_m && addr[9:8] != 2'b00) assert (denied);
    if (!priv_m && addr[11:8] != 4'hC && addr[9:8] == 2'b00) assert (!denied);
  end

  // A counter is readable in U only with its bit of mcounteren.
  (* anyconst *) wire [4:0] idx;
  always @(*) if (f_past && !priv_m && addr == 12'h306) assert (known);
  reg [31:0] counteren = 0;
  always @(posedge clk) begin
    if (reset) counteren <= 0;
    else if (we && addr == 12'h306) counteren <= wdata & 32'h00000007;
  end
  // pr_counteren (probe of dut.counteren_q) ties the shadow to the register, which the induction needs.
  wire [31:0] pr_counteren;
  always @(*) if (f_past) assert (pr_counteren == counteren);
  always @(*) if (f_past && !priv_m && (addr == {7'b1100000, idx} || addr == {7'b1100100, idx}))
    assert (denied == !counteren[idx]);

`ifdef COVER
  always @(*) begin
    cover (f_past && !priv_m && !denied && addr == 12'hC00);
    cover (f_past && !priv_m && data_priv_m == 1'b0);
    cover (f_past && priv_m && !data_priv_m);
  end
`endif
endmodule
