// Properties of pmp_check (combinational, 16 entries) against a reference model written from the manual: the lowest
// numbered matching entry decides, TOR takes the previous pmpaddr as its floor whatever that entry's mode, the NAPOT
// mask bits are ignored, M mode passes an unlocked entry and an access nothing matches.
module props (input clk);
  (* anyseq *) wire [31:0] addr;
  (* anyseq *) wire [127:0] cfg;
  (* anyseq *) wire [511:0] paddr, napot;
  (* anyseq *) wire priv_m, rd, wr, ex;
  wire allowed;

  pmp_check dut (.i_addr(addr), .i_cfg(cfg), .i_paddr(paddr), .i_napot(napot), .i_priv_m(priv_m), .i_read(rd),
    .i_write(wr), .i_exec(ex), .i_secfg(2'b00), .o_allowed(allowed));

  wire [31:0] word = {2'b00, addr[31:2]};

  wire [15:0] hit, grant;
  genvar i;
  generate
    for (i = 0; i < 16; i = i + 1) begin : entry
      wire [7:0] c = cfg[8 * i +: 8];
      wire [31:0] top = paddr[32 * i +: 32];
      wire [31:0] floor_addr;
      if (i == 0) begin : first
        assign floor_addr = 32'h0;
      end else begin : next
        assign floor_addr = paddr[32 * (i - 1) +: 32];
      end
      assign hit[i] = c[4:3] == 2'b01 ? (word >= floor_addr && word < top) :
                      c[4:3] == 2'b10 ? word == top :
                      c[4:3] == 2'b11 ? ((word ^ top) & ~napot[32 * i +: 32]) == 32'h0 : 1'b0;
      assign grant[i] = (priv_m && !c[7]) || (rd && c[0]) || (wr && c[1]) || (ex && c[2]);
    end
  endgenerate

  // The lowest hit, one-hot.
  wire [15:0] first_hit = hit & (~hit + 16'd1);

  always @(*) begin
    if (hit == 16'h0) assert (allowed == priv_m);
    else assert (allowed == |(first_hit & grant));
  end

`ifdef COVER
  always @(*) begin
    cover (hit == 16'h0 && !allowed);
    cover (hit[15] && hit[14:0] == 15'h0 && allowed && !priv_m);
    cover (priv_m && !allowed);
    cover (!priv_m && allowed && cfg[4:3] == 2'b01);
  end
`endif
endmodule
