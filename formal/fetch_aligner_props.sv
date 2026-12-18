// Properties of fetch_aligner, checked on the Verilog netlist GHDL synthesizes. The memory is four arbitrary words,
// repeated over the whole address space. The environment follows the contract of stage_if with the PC it drives: the
// PC moves by the size of the instruction when it advances with an answered and complete instruction, stays when it
// does not advance or the instruction is partial, and a redirection (or the replay after an unanswered fetch) loads any
// half word address and raises i_kill. A fetch that is not answered returns arbitrary data.
module props (input clk);
  (* anyconst *) wire [31:0] word0, word1, word2, word3;
  (* anyconst *) wire [30:0] start;
  (* anyseq *) wire advance, waiting, redirect;
  (* anyseq *) wire [30:0] target;
  (* anyseq *) wire [31:0] junk;

  reg [31:0] pc;
  reg replay = 1'b0;
  reg [1:0] age = 2'd0;
  wire rst = age == 2'd0;

  wire [31:0] fetch_addr, fetch_addr_nx, instr;
  wire needs_word, half, partial;
  wire [31:0] pc4 = pc + 32'd4;
  wire answered = !(waiting && needs_word);
  wire kill = redirect || replay;

  function [31:0] mem(input [31:0] addr);
    case (addr[3:2])
      2'd0: mem = word0;
      2'd1: mem = word1;
      2'd2: mem = word2;
      default: mem = word3;
    endcase
  endfunction

  function [15:0] halfword(input [31:0] addr);
    reg [31:0] word;
    begin
      word = mem(addr);
      halfword = addr[1] ? word[31:16] : word[15:0];
    end
  endfunction

  fetch_aligner dut (
    .i_clk(clk), .i_rst(rst), .i_pc(pc), .i_pc4(pc4), .i_word(answered ? mem(fetch_addr) : junk), .i_beyond(1'b0),
    .i_wait(!answered), .i_advance(advance), .i_kill(kill), .o_fetch_addr(fetch_addr), .o_fetch_addr_nx(fetch_addr_nx),
    .o_needs_word(needs_word), .o_instr(instr), .o_half(half), .o_partial(partial));

  wire [15:0] low = halfword(pc), high = halfword(pc + 32'd2);
  wire is_half = low[1:0] != 2'b11;
  wire [31:0] next_pc = pc + (is_half ? 32'd2 : 32'd4);

  always @(posedge clk) begin
    if (age != 2'd3) age <= age + 2'd1;
    // the replay comes in the cycle after an advance on an unanswered fetch
    replay <= !rst && !kill && advance && !answered;
    if (rst) pc <= {start, 1'b0};
    else if (redirect) pc <= {target, 1'b0};
    else if (!replay && advance && answered && !partial) pc <= next_pc;
  end

`ifdef PROBES
  // Probes of the half word register of the aligner, for the induction proof.
  wire [15:0] pr_buf;
  wire pr_valid;

  always @(*) begin
    // 0. Invariant: a valid half word register holds the low half of the instruction at the PC, except in the cycle
    // that repeats an unanswered fetch, where the PC moved ahead and the register is dropped.
    if (!rst && !replay && pr_valid) assert (pc[1] && pr_buf == low);
  end
`endif

  always @(*) begin
    if (!rst && !replay) begin
      // 1. The fetch address is a word address: the word of the PC or the next one.
      assert (fetch_addr[1:0] == 2'b00);
      assert (fetch_addr == {pc[31:2], 2'b00} || fetch_addr == {pc4[31:2], 2'b00});
      // 2. An answered and complete instruction is the one in memory, with its size.
      if (answered && !partial) begin
        assert (half == is_half);
        assert (instr[15:0] == low);
        if (!is_half) assert (instr[31:16] == high);
      end
      // 3. Only a half word address without the half word register is a fill cycle, whatever the instruction.
      if (answered && partial) assert (pc[1]);
    end
  end

  // 4. The address announced for the next cycle is the one read in it (early fetch).
  reg [31:0] nx_q;
  reg nx_valid = 1'b0;
  always @(posedge clk) begin
    nx_q <= fetch_addr_nx;
    nx_valid <= !rst && !kill && answered;
    // (a cycle that needs no word, the instruction being all in the half word register, reads nothing)
    if (nx_valid && !kill && needs_word) assert (fetch_addr == nx_q);
  end

`ifdef COVER
  always @(*) begin
    cover (!rst && answered && !partial && pc[1] && !half && needs_word);
    cover (!rst && answered && partial);
    cover (!rst && !needs_word && half);
    cover (!rst && !answered);
  end
`endif
endmodule
