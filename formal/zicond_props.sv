// Properties of zicond_unit (combinational), checked on the Verilog netlist GHDL synthesizes.
// The model is Zicond 1.0.0 (chapter 10 of the unprivileged manual): czero.eqz gives zero when rs2 is zero and
// rs1 otherwise, and czero.nez gives zero when rs2 is not zero and rs1 otherwise. Any other operation code leaves
// rs1 through. The operation codes are the ones the decoder hands to the EX stage.
module props (input clk);
  (* anyseq *) wire [4:0] op;
  (* anyseq *) wire [31:0] rs1, rs2;
  wire [31:0] result;

  zicond_unit dut (.i_op(op), .i_rs1(rs1), .i_rs2(rs2), .o_result(result));

  localparam ALU_CZERO_EQZ = 5'b01100, ALU_CZERO_NEZ = 5'b01110;

  always @(*) begin
    // 1. czero.eqz: zero when rs2 is zero.
    if (op == ALU_CZERO_EQZ && rs2 == 32'h0) assert (result == 32'h0);
    // 2. czero.eqz: rs1 when rs2 is not zero.
    if (op == ALU_CZERO_EQZ && rs2 != 32'h0) assert (result == rs1);
    // 3. czero.nez: zero when rs2 is not zero.
    if (op == ALU_CZERO_NEZ && rs2 != 32'h0) assert (result == 32'h0);
    // 4. czero.nez: rs1 when rs2 is zero.
    if (op == ALU_CZERO_NEZ && rs2 == 32'h0) assert (result == rs1);
    // 5. No other operation code zeroes the result.
    if (op != ALU_CZERO_EQZ && op != ALU_CZERO_NEZ) assert (result == rs1);
    // 6. The result is never anything but zero or rs1.
    assert (result == 32'h0 || result == rs1);
  end

`ifdef COVER
  always @(*) begin
    cover (op == ALU_CZERO_EQZ && rs2 == 32'h0 && rs1 != 32'h0);
    cover (op == ALU_CZERO_EQZ && rs2 == 32'h80000000);
    cover (op == ALU_CZERO_NEZ && rs2 == 32'h0 && rs1 != 32'h0);
    cover (op == ALU_CZERO_NEZ && rs2 == 32'h1);
    cover (op != ALU_CZERO_EQZ && op != ALU_CZERO_NEZ);
  end
`endif
endmodule
