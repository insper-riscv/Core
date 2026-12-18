// Properties of csr_pmp_bank (16 entries): the NAPOT mask follows pmpaddr, pmpcfg is WARL, and a locked entry (and
// the pmpaddr below a locked TOR entry) keeps its value until reset.
module props (input clk);
  (* anyseq *) wire reset, we;
  (* anyseq *) wire [11:0] addr;
  (* anyseq *) wire [31:0] wdata;
  wire known, locked;
  wire [31:0] rdata;
  wire [127:0] cfg;
  wire [511:0] paddr, napot;

  csr_pmp_bank dut (.i_clk(clk), .i_rst(reset), .i_addr(addr), .i_wdata(wdata), .i_we(we), .o_known(known),
    .o_rdata(rdata), .o_cfg(cfg), .o_paddr(paddr), .o_napot(napot), .o_locked(locked));

  initial assume (reset);

  reg f_past = 0, p_reset = 1;
  reg [127:0] p_cfg = 0;
  reg [511:0] p_paddr = 0;
  always @(posedge clk) begin
    f_past <= 1;
    p_reset <= reset;
    p_cfg <= cfg;
    p_paddr <= paddr;
  end

  // The whole CSR range answers, and nothing else.
  always @(*) assert (known == (addr >= 12'h3A0 && addr <= 12'h3EF));
  // Entries above the 16th read zero.
  always @(*) if ((addr >= 12'h3A4 && addr <= 12'h3AF) || addr >= 12'h3C0) assert (!known || rdata == 32'h0);

  genvar i;
  generate
    for (i = 0; i < 16; i = i + 1) begin : entry
      wire [7:0] c = cfg[8 * i +: 8];
      wire [31:0] a = paddr[32 * i +: 32];
      always @(*) if (f_past) begin
        assert (c[6:5] == 2'b00);
        assert (!c[1] || c[0]);
        assert (napot[32 * i +: 32] == (a ^ (a + 32'd1)));
      end
      always @(*) if (f_past && !p_reset && p_cfg[8 * i + 7]) begin
        assert (c == p_cfg[8 * i +: 8]);
        assert (a == p_paddr[32 * i +: 32]);
      end
      if (i < 15) begin : below
        always @(*) if (f_past && !p_reset && p_cfg[8 * (i + 1) + 7] && p_cfg[8 * (i + 1) + 3 +: 2] == 2'b01)
          assert (a == p_paddr[32 * i +: 32]);
      end
      always @(*) if (f_past && p_reset) assert (c == 8'h0 && a == 32'h0);
    end
  endgenerate

`ifdef COVER
  always @(*) begin
    cover (f_past && locked);
    cover (f_past && !p_reset && paddr[31:0] != p_paddr[31:0]);
    cover (f_past && !p_reset && p_cfg[15] && we && addr == 12'h3B0);
  end
`endif
endmodule
