// Properties of bitmanip_ex (the slow bit operations wait one cycle), checked on the Verilog netlist GHDL
// synthesizes, from reset. The reference is the combinational bitmanip_units with the same operands.
// With the inputs held while the pipeline is held (as the core does), for an instruction in EX that no MEM
// exception discards: the wait asks for a cycle only for a valid instruction, the pipeline is held in that cycle,
// and in every other cycle the result is the reference one. The wait is not repeated.
module props (input clk);
  (* anyseq *) wire rst, valid, discard, run;
  (* anyseq *) wire [10:0] unit;
  (* anyseq *) wire [4:0] op;
  (* anyseq *) wire [6:0] opcode;
  (* anyseq *) wire [31:0] rs1, rs2, imm;
  wire [31:0] result, ref;
  wire waiting;

  bitmanip_ex_wrap dut (.i_clk(clk), .i_rst(rst), .i_valid(valid), .i_discard(discard), .i_run(run), .i_unit(unit),
    .i_op(op), .i_opcode(opcode), .i_rs1(rs1), .i_rs2(rs2), .i_imm(imm), .o_result(result), .o_wait(waiting),
    .o_ref(ref));

  reg init = 1'b1;
  reg held = 1'b0;
  reg done_seen = 1'b0;
  reg [10:0] p_unit;
  reg [4:0] p_op;
  reg [6:0] p_opcode;
  reg [31:0] p_rs1, p_rs2, p_imm;
  reg p_valid;

  always @(posedge clk) begin
    init <= 1'b0;
    // The wait of the instruction in EX is done until the pipeline advances.
    done_seen <= rst ? 1'b0 : waiting ? 1'b1 : run ? 1'b0 : done_seen;
    // The pipeline was held in the previous cycle: by the wait, or by another reason with run low.
    held <= !run || waiting;
    p_unit <= unit; p_op <= op; p_opcode <= opcode; p_rs1 <= rs1; p_rs2 <= rs2; p_imm <= imm; p_valid <= valid;
  end

  wire stable = unit == p_unit && op == p_op && opcode == p_opcode && rs1 == p_rs1 && rs2 == p_rs2 && imm == p_imm
                && valid == p_valid;

  always @(*) begin
    // Starts in reset, one bit unit at most (bits 5 to 10), and a wait holds the pipeline.
    if (init) assume (rst);
    assume ((unit & (unit - 11'd1)) == 11'd0);
    assume (unit[4:0] == 5'd0);
    // The wait does not depend on the operands, and the arithmetic is proven by bitmanip_props. A narrow second
    // operand of the carry-less product (bit 9, Zbc) keeps yices from redoing that proof between the two copies.
    if (unit[9]) assume (rs2[31:4] == 28'd0);
    if (waiting) assume (!run);
    // A held pipeline holds the instruction.
    if (!init && held) assume (stable);
  end

  always @(*) begin
    if (!init && !rst) begin
      // 1. The wait is for a valid instruction that no exception discards, and the result stays zero.
      if (waiting) assert (valid && !discard && result == 32'd0);
      // 3. The wait is not repeated while the pipeline is held for another reason.
      if (done_seen) assert (!waiting);
      // 2. Any other cycle of an instruction in EX gives the reference result.
      if (valid && !discard && !waiting) assert (result == ref);
    end
  end

`ifdef COVER
  always @(*) begin
    if (!init && !rst) begin
      cover (waiting);
      cover (!waiting && valid && !discard && held && result != 32'd0 && result == ref);
      cover (!waiting && valid && !discard && !held && result != 32'd0);
    end
  end
`endif
endmodule
