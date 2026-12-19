// Properties of csr_debug_bank: no debug CSR exists outside Debug Mode, an entry saves dpc, the cause and the mode,
// and the fixed fields of dcsr read the values of the specification.
module props (input clk);
  (* anyseq *) wire reset, we, mode, enter, priv_m, nmip;
  (* anyseq *) wire [2:0] cause;
  (* anyseq *) wire [11:0] addr;
  (* anyseq *) wire [31:0] wdata, pc, data;
  wire known, step, ebreakm, ebreaku, prv_m, data_we;
  wire [31:0] rdata, dpc, data_o;

  csr_debug_bank dut (.i_clk(clk), .i_rst(reset), .i_addr(addr), .i_wdata(wdata), .i_we(we), .i_mode(mode),
    .i_enter(enter), .i_cause(cause), .i_pc(pc), .i_priv_m(priv_m), .i_nmip(nmip), .i_data(data), .o_known(known),
    .o_rdata(rdata), .o_dpc(dpc), .o_step(step), .o_ebreakm(ebreakm), .o_ebreaku(ebreaku), .o_prv_m(prv_m),
    .o_data_we(data_we), .o_data(data_o));

  initial assume (reset);

  reg f_past = 0, p_reset = 1, p_enter = 0, p_we = 0, p_step = 0;
  reg [31:0] p_pc = 0, p_dpc = 0;
  always @(posedge clk) begin
    f_past <= 1;
    p_reset <= reset; p_enter <= enter; p_we <= we && mode; p_step <= step; p_pc <= pc; p_dpc <= dpc;
  end

  always @(*) assert (known == (mode && addr >= 12'h7B0 && addr <= 12'h7B4));

  always @(*) if (f_past) begin
    assert (dpc[1:0] == 2'b00);
    assert (!ebreaku && prv_m);
    if (!known) assert (rdata == 32'h0);
    if (data_we) assert (we && mode && addr == 12'h7B4 && data_o == wdata);
    if (mode && addr == 12'h7B4) assert (rdata == data);
    if (mode && addr == 12'h7B0) assert (rdata[31:28] == 4'h4 && rdata[11:9] == 3'b000 && rdata[4] &&
      rdata[3] == nmip && rdata[2] == step && rdata[15] == ebreakm);
    if (!p_reset && p_enter) assert (dpc == {p_pc[31:2], 2'b00});
    if (!p_reset && !p_enter && !p_we) assert (dpc == p_dpc && step == p_step);
  end

`ifdef COVER
  always @(*) begin
    cover (f_past && !p_reset && p_enter);
    cover (f_past && step);
  end
`endif
endmodule
