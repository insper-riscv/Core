// Properties of decode_hub (combinational), checked on the Verilog netlist GHDL synthesizes with every extension
// that has a decoder enabled: for any 32-bit word, at most one decoder claims the instruction.
// o_claims: bit 0 RV32I (control_unit), 1 M, 2 Zicond, 3 Zimop, 4 Zicsr and 5 Zifencei.
module props (input clk);
  (* anyseq *) wire [31:0] instr;
  wire [5:0] claims;

  decode_hub dut (.i_instr(instr), .o_claims(claims));

  always @(*) begin
    // Zero or one bit set.
    assert ((claims & (claims - 6'd1)) == 6'd0);
  end

`ifdef COVER
  genvar i;
  generate
    for (i = 0; i < 6; i = i + 1) begin : gen_claim
      always @(*) cover (claims[i]);
    end
  endgenerate
  always @(*) cover (claims == 6'd0);
`endif
endmodule
