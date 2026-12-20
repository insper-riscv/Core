// Properties of zcmp_sequencer, checked on the Verilog netlist GHDL synthesizes. The word in IF/ID is any 32 bit
// value, valid or not, constant as it is while the sequence holds the stage. The acceptance by ID/EX and the flush are
// free. The model below follows the Zc* chapter of the unprivileged manual and shares no code with the VHDL: it
// decodes the instruction, counts the micro-operations already accepted and names the 32 bit instruction of the step.
module props (input clk);
  (* anyconst *) wire [31:0] word;
  (* anyconst *) wire valid;
  (* anyseq *) wire accept, flush;

  reg age = 1'b0;
  wire rst = !age;

  wire active, more;
  wire [31:0] instr;

  zcmp_sequencer dut (
    .i_clk(clk), .i_rst(rst), .i_instr(word), .i_valid(valid), .i_accept(accept), .i_flush(flush),
    .o_active(active), .o_instr(instr), .o_more(more));

  wire [15:0] c = word[15:0];
  wire q2 = c[1:0] == 2'b10 && c[15:13] == 3'b101;
  wire is_stack = q2 && c[12:11] == 2'b11 && !c[8];
  wire is_move = q2 && c[12:10] == 3'b011 && c[5];
  wire is_push = is_stack && c[10:9] == 2'b00;
  wire is_retz = is_stack && c[10:9] == 2'b10;
  wire is_ret = is_stack && c[10];
  wire is_mva = is_move && c[6];

  // Register list: ra, s0, s1 and s2 on. rlist 15 has s0 to s11, and rlist below 4 is reserved.
  wire [3:0] rlist = c[7:4];
  wire listed = rlist >= 4'd4;
  wire [4:0] count = rlist == 4'd15 ? 5'd13 : {1'b0, rlist} - 5'd3;
  wire [11:0] base = rlist == 4'd15 ? 12'd64 : rlist >= 4'd12 ? 12'd48 : rlist >= 4'd8 ? 12'd32 : 12'd16;
  wire [11:0] adj = base + {6'b0, c[3:2], 4'b0};

  // Saved registers of the moves: s0 and s1 are x8 and x9, s2 to s7 are x18 to x23.
  wire [4:0] r1 = c[9:7] < 3'd2 ? {4'b0100, c[7]} : {2'b10, c[9:7]};
  wire [4:0] r2 = c[4:2] < 3'd2 ? {4'b0100, c[2]} : {2'b10, c[4:2]};

  wire legal_stack = is_stack && listed;
  wire legal_move = is_move && (is_mva || c[9:7] != c[4:2]);

  // Micro-operations of the instruction: one per register, the stack adjust, a0 = 0 and the return.
  wire [4:0] total = legal_stack ? count + 5'd1 + {4'b0, is_retz} + {4'b0, is_ret} : legal_move ? 5'd2 : 5'd1;

  reg [4:0] step = 5'd0;
  always @(posedge clk) begin
    age <= 1'b1;
    if (rst || flush) step <= 5'd0;
    else if (accept && active) step <= more ? step + 5'd1 : 5'd0;
  end

  wire [4:0] reg_of_step = step == 5'd0 ? 5'd1 : step == 5'd1 ? 5'd8 : step == 5'd2 ? 5'd9 : 5'd15 + step;
  // Distance in bytes from the top of the frame down to the slot of this register.
  wire [11:0] below = {5'b0, count - step, 2'b0};
  wire [11:0] store_offset = 12'd0 - below;
  wire [11:0] load_offset = adj - below;
  wire [11:0] sp_step = is_push ? 12'd0 - adj : adj;

  wire [31:0] sw = {store_offset[11:5], reg_of_step, 5'd2, 3'b010, store_offset[4:0], 7'b0100011};
  wire [31:0] lw = {load_offset, 5'd2, 3'b010, reg_of_step, 7'b0000011};
  wire [31:0] addi_sp = {sp_step, 5'd2, 3'b000, 5'd2, 7'b0010011};
  wire [31:0] li_a0 = {12'd0, 5'd0, 3'b000, 5'd10, 7'b0010011};
  wire [31:0] ret = {12'd0, 5'd1, 3'b000, 5'd0, 7'b1100111};
  wire [31:0] mva01s = {12'd0, step == 5'd0 ? r1 : r2, 3'b000, step == 5'd0 ? 5'd10 : 5'd11, 7'b0010011};
  wire [31:0] mvsa01 = {12'd0, step == 5'd0 ? 5'd10 : 5'd11, 3'b000, step == 5'd0 ? r1 : r2, 7'b0010011};

  wire [31:0] wanted =
    legal_stack ? (step < count ? (is_push ? sw : lw) :
                   step == count ? addi_sp :
                   (is_retz && step == count + 5'd1) ? li_a0 : ret) :
    legal_move ? (is_mva ? mva01s : mvsa01) : 32'hffffffff;

`ifdef PROBES
  // The counter of the netlist is the count of the model, which makes the induction step short.
  wire [3:0] pr_idx;
  always @(*) if (!rst) assert (pr_idx == step);
`endif

  always @(*) begin
    if (!rst) begin
      // 1. Only a valid cm.push, cm.pop, cm.popret, cm.popretz, cm.mva01s or cm.mvsa01 is taken, the reserved
      //    forms included, which leave as one illegal instruction.
      assert (active == (valid && (is_stack || is_move)));
      // 2. The sequence has exactly the length of the instruction and ends.
      assert (step < total);
      assert (more == (active && step != total - 5'd1));
      // 3. Every micro-operation is the one of the manual: the memory accesses first, sp after them, a0 and the
      //    return last.
      if (active) assert (instr == wanted);
    end
  end

`ifdef COVER
  always @(*) begin
    cover (!rst && active && !more && is_push && rlist == 4'd15);
    cover (!rst && active && !more && is_retz && rlist == 4'd15);
    cover (!rst && active && !more && legal_move && step == 5'd1);
    cover (!rst && active && flush && step == 5'd5);
  end
`endif
endmodule
