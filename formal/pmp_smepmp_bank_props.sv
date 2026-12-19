// Properties of csr_pmp_bank with Smepmp (16 entries): MML and MMWP only rise until reset, RLB cannot rise while an
// entry is locked, W without R only appears under MML, a locked entry keeps its value without RLB, and under MML no
// write without RLB creates a locked rule with execution.
module props (input clk);
  (* anyseq *) wire reset, we;
  (* anyseq *) wire [11:0] addr;
  (* anyseq *) wire [31:0] wdata;
  wire known, locked;
  wire [31:0] rdata;
  wire [127:0] cfg;
  wire [511:0] paddr, napot;
  wire [1:0] secfg;

  csr_pmp_bank dut (.i_clk(clk), .i_rst(reset), .i_addr(addr), .i_wdata(wdata), .i_we(we), .o_known(known),
    .o_rdata(rdata), .o_cfg(cfg), .o_paddr(paddr), .o_napot(napot), .o_locked(locked), .o_secfg(secfg));

  initial assume (reset);

  // RLB as software sees it, tracked from the writes to mseccfg.
  wire [15:0] l_bits;
  wire [15:0] new_exec_rule;
  reg f_past = 0, p_reset = 1;
  reg [127:0] p_cfg = 0;
  reg [511:0] p_paddr = 0;
  reg [1:0] p_secfg = 0;
  reg rlb = 0, p_rlb = 0;
  always @(posedge clk) begin
    f_past <= 1;
    p_reset <= reset;
    p_cfg <= cfg;
    p_paddr <= paddr;
    p_secfg <= secfg;
    p_rlb <= rlb;
    if (reset) rlb <= 1'b0;
    else if (we && addr == 12'h747 && (rlb || l_bits == 16'h0)) rlb <= wdata[2];
  end

  // pr_rlb (probe of the RLB register of the mseccfg bank) ties the model to it, which the induction needs.
  wire pr_rlb;
  always @(*) if (f_past) assert (pr_rlb == rlb);

  // mseccfg reads back the three bits and mseccfgh reads zero.
  always @(*) if (f_past) begin
    if (addr == 12'h747) assert (known && rdata == {29'h0, rlb, secfg});
    if (addr == 12'h757) assert (known && rdata == 32'h0);
    assert (known == (addr == 12'h747 || addr == 12'h757 || (addr >= 12'h3A0 && addr <= 12'h3EF)));
  end

  // MML and MMWP are sticky, and either of them makes M mode checked.
  always @(*) if (f_past && !p_reset) assert ((p_secfg & ~secfg) == 2'b00);
  always @(*) if (f_past && p_reset) assert (secfg == 2'b00);
  always @(*) if (secfg != 2'b00) assert (locked);

  genvar i;
  generate
    for (i = 0; i < 16; i = i + 1) begin : entry
      wire [7:0] c = cfg[8 * i +: 8];
      wire [31:0] a = paddr[32 * i +: 32];
      assign l_bits[i] = c[7];
      // LRWX of 1001, 1010, 1011 or 1101.
      wire [3:0] lrwx = {c[7], c[0], c[1], c[2]};
      assign new_exec_rule[i] = lrwx == 4'b1001 || lrwx == 4'b1010 || lrwx == 4'b1011 || lrwx == 4'b1101;
      always @(*) if (f_past) begin
        assert (c[6:5] == 2'b00);
        if (!secfg[0]) assert (!c[1] || c[0]);
      end
      always @(*) if (f_past && !p_reset && p_cfg[8 * i + 7] && !p_rlb) begin
        assert (c == p_cfg[8 * i +: 8]);
        assert (a == p_paddr[32 * i +: 32]);
      end
      always @(*) if (f_past && !p_reset && p_secfg[0] && !p_rlb && c != p_cfg[8 * i +: 8])
        assert (!new_exec_rule[i]);
    end
  endgenerate

`ifdef COVER
  always @(*) begin
    cover (f_past && secfg[0] && cfg[7:0] != p_cfg[7:0]);
    cover (f_past && rlb && p_cfg[7] && cfg[7:0] != p_cfg[7:0]);
  end
`endif
endmodule
