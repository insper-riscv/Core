// Properties of the whole multdiv, checked in a reduced width (-DW) on the Verilog netlist that GHDL
// synthesizes from the VHDL, once for each circuit that the generics select. The model is the EX stage: an
// instruction stays put from the cycle it enters until the cycle in which the stall falls. In that cycle the
// result is the one of the reference operators of the language, whatever came before (a fused pair included);
// a multiplication that does not fuse takes exactly -DMUL_STALL cycles of stall whatever the operands, and no
// instruction takes more than -DMAX_STALL.
module props (input clk);
  (* anyseq *) wire reset, valid, is_muldiv;
  (* anyseq *) wire [2:0] funct3;
  (* anyseq *) wire [`W-1:0] a, b;
  wire [`W-1:0] result;
  wire stall, busy, done, fused;

  multdiv dut (.i_clk(clk), .i_rst(reset), .i_valid(valid), .i_is_muldiv(is_muldiv), .i_funct3(funct3),
    .i_a(a), .i_b(b), .o_result(result), .o_stall(stall), .o_busy(busy), .o_done(done), .o_fused(fused));

  // The registers have no initial value: the first clock is a reset, and it does not come back.
  reg started = 0;
  always @(posedge clk) started <= 1;
  always @* assume (reset == !started);

  reg p_stall = 0, p_valid = 0, p_is_muldiv = 0;
  reg [2:0] p_funct3 = 0;
  reg [`W-1:0] p_a = 0, p_b = 0;
  reg [7:0] count = 0;
  reg p_fused = 0;
  always @(posedge clk) begin
    p_stall <= stall && !reset;
    p_valid <= valid; p_is_muldiv <= is_muldiv; p_funct3 <= funct3; p_a <= a; p_b <= b;
    count <= (stall && !reset) ? count + 1 : 0;
    p_fused <= (fused || p_fused) && stall && !reset;
  end
  always @* if (p_stall)
    assume (valid == p_valid && is_muldiv == p_is_muldiv && funct3 == p_funct3 && a == p_a && b == p_b);

  // Reference results.
  wire signed [`W:0] sa = {(funct3 != 3'b011) && a[`W-1], a};
  wire signed [`W:0] sb = {(funct3 < 3'b010) && b[`W-1], b};
  wire signed [2*`W+1:0] product = sa * sb;
  wire [`W-1:0] want_mul = funct3 == 3'b000 ? product[`W-1:0] : product[2*`W-1:`W];

  wire is_unsigned = funct3[0];
  wire by_zero = b == 0;
  wire overflow = !is_unsigned && a == {1'b1, {(`W-1){1'b0}}} && b == {`W{1'b1}};
  wire neg_a = !is_unsigned && a[`W-1];
  wire neg_b = !is_unsigned && b[`W-1];
  wire [`W-1:0] abs_a = neg_a ? -a : a;
  wire [`W-1:0] abs_b = neg_b ? -b : b;
  wire [`W-1:0] abs_q = by_zero ? {`W{1'b0}} : abs_a / abs_b;
  wire [`W-1:0] abs_r = by_zero ? {`W{1'b0}} : abs_a % abs_b;
  wire [`W-1:0] want_q = by_zero ? {`W{1'b1}} : overflow ? a : (neg_a ^ neg_b) ? -abs_q : abs_q;
  wire [`W-1:0] want_r = by_zero ? a : overflow ? {`W{1'b0}} : neg_a ? -abs_r : abs_r;
  wire [`W-1:0] want = !funct3[2] ? want_mul : funct3[1] ? want_r : want_q;

  wire executing = started && valid && is_muldiv;
  wire ends = executing && p_stall && !stall;

  always @(posedge clk) if (started) begin
    // 1. The stall rises in the first cycle of the instruction.
    if (executing && !p_stall) assert (stall);
    // 2. The result of the cycle in which the stall falls is the reference one.
    if (ends) assert (result == want);
    // 3. A multiplication has a fixed latency (3 cycles of stall when fused).
    if (ends && !funct3[2]) assert (count == (p_fused ? 3 : `MUL_STALL));
    // 4. No instruction stalls longer than the slowest one.
    assert (count <= `MAX_STALL);
    // 5. Without an M instruction there is no stall.
    if (!executing && !p_stall) assert (!stall);
  end

`ifdef COVER
  always @(posedge clk) if (started) begin
    cover (ends && !funct3[2] && !p_fused);
    cover (ends && funct3[2] && !p_fused);
    cover (ends && p_fused && !funct3[2]);
    cover (ends && p_fused && funct3[2]);
  end
`endif
endmodule
