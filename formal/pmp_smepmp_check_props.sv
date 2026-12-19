// Properties of pmp_check with Smepmp (combinational, 16 entries) against the truth table of the manual: the lowest
// numbered matching entry decides, with MML its LRWX bits are looked up in the table, and an access nothing matches is
// denied in M mode by MMWP, or by MML when it is a fetch. Exactly one of read, write and fetch is asked at a time.
module props (input clk);
  (* anyseq *) wire [31:0] addr;
  (* anyseq *) wire [127:0] cfg;
  (* anyseq *) wire [511:0] paddr, napot;
  (* anyseq *) wire [1:0] secfg;
  (* anyseq *) wire priv_m, rd, wr, ex;
  wire allowed;

  pmp_check dut (.i_addr(addr), .i_cfg(cfg), .i_paddr(paddr), .i_napot(napot), .i_priv_m(priv_m), .i_read(rd),
    .i_write(wr), .i_exec(ex), .i_secfg(secfg), .o_allowed(allowed));

  wire mml = secfg[0];
  wire mmwp = secfg[1];
  wire [31:0] word = {2'b00, addr[31:2]};

  // {M mode R W X, U mode R W X} of each LRWX value, in the order of the table of the manual.
  function [5:0] mml_rights(input [3:0] lrwx);
    case (lrwx)
      4'b0000: mml_rights = 6'b000_000;
      4'b0001: mml_rights = 6'b000_001;
      4'b0010: mml_rights = 6'b110_100;
      4'b0011: mml_rights = 6'b110_110;
      4'b0100: mml_rights = 6'b000_100;
      4'b0101: mml_rights = 6'b000_101;
      4'b0110: mml_rights = 6'b000_110;
      4'b0111: mml_rights = 6'b000_111;
      4'b1000: mml_rights = 6'b000_000;
      4'b1001: mml_rights = 6'b001_000;
      4'b1010: mml_rights = 6'b001_001;
      4'b1011: mml_rights = 6'b101_001;
      4'b1100: mml_rights = 6'b100_000;
      4'b1101: mml_rights = 6'b101_000;
      4'b1110: mml_rights = 6'b110_000;
      default: mml_rights = 6'b100_100;
    endcase
  endfunction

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
      wire [5:0] rights = mml_rights({c[7], c[0], c[1], c[2]});
      wire [2:0] mine = priv_m ? rights[5:3] : rights[2:0];
      assign grant[i] = mml ? |(mine & {rd, wr, ex}) :
                        (priv_m && !c[7]) || (rd && c[0]) || (wr && c[1]) || (ex && c[2]);
    end
  endgenerate

  // The lowest hit, one-hot.
  wire [15:0] first_hit = hit & (~hit + 16'd1);

  always @(*) begin
    assume ({1'b0, rd} + {1'b0, wr} + {1'b0, ex} == 2'd1);
    if (hit == 16'h0) assert (allowed == (priv_m && !mmwp && !(mml && ex)));
    else assert (allowed == |(first_hit & grant));
  end

`ifdef COVER
  always @(*) begin
    cover (mml && priv_m && ex && hit != 16'h0 && allowed);
    cover (mml && priv_m && ex && hit != 16'h0 && !allowed);
    cover (mmwp && priv_m && hit == 16'h0 && !allowed);
    cover (mml && !priv_m && wr && allowed);
  end
`endif
endmodule
