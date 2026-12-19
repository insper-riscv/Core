// Property of debug_instr_filter, for every 32 bit word: what reaches the pipeline is the word itself or zero, and
// no control transfer, AUIPC, trap return or compressed encoding reaches it.
module props (input clk);
  (* anyseq *) wire [31:0] instr;
  wire [31:0] out;
  wire dret, ebreak;

  debug_instr_filter dut (.i_instr(instr), .o_instr(out), .o_dret(dret), .o_ebreak(ebreak));

  wire [6:0] op = instr[6:0];
  wire xret = op == 7'b1110011 && instr[14:12] == 3'b000 && (instr[31:20] == 12'h302 || instr[31:20] == 12'h702);
  wire bad = op == 7'b1100011 || op == 7'b1101111 || op == 7'b1100111 || op == 7'b0010111 || xret ||
    instr[1:0] != 2'b11;

  always @(*) begin
    assert (out == (bad ? 32'h0 : instr));
    assert (dret == (instr == 32'h7B200073));
    assert (ebreak == (instr == 32'h00100073));
  end

`ifdef COVER
  always @(*) begin
    cover (dret);
    cover (!bad && out != 32'h0);
  end
`endif
endmodule
