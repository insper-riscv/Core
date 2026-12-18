// Properties of zcmt_sequencer, checked on the Verilog netlist GHDL synthesizes. The instruction in IF/ID
// is any 16 bit word and jvt any base aligned to 64 bytes, both constant, as they are while the stage waits. The
// memory answers when it wants with any word, and the flush, the older CSR instruction, the denial and the acceptance
// are free.
module props (input clk);
  (* anyconst *) wire [15:0] half;
  (* anyconst *) wire [25:0] base;
  (* anyseq *) wire flush, older, ready, denied, accept;
  (* anyseq *) wire [31:0] word;

  reg [1:0] age = 2'd0;
  wire rst = age == 2'd0;

  wire active, waiting, fetch, fault;
  wire [31:0] instr, addr, value;
  wire [31:0] jvt = {base, 6'b0};
  wire [31:0] entry = jvt + {22'b0, half[9:2], 2'b00};
  wire is_jump = half[15:10] == 6'b101000 && half[1:0] == 2'b10;

  zcmt_sequencer dut (
    .i_clk(clk), .i_rst(rst), .i_instr({16'h0, half}), .i_valid(1'b1), .i_accept(accept), .i_flush(flush),
    .i_older_csr(older), .i_jvt(jvt), .i_word(word), .i_word_ready(ready), .i_denied(denied), .o_active(active),
    .o_wait(waiting), .o_instr(instr), .o_fetch(fetch), .o_addr(addr), .o_value(value), .o_fault(fault));

  wire done = active && !waiting;

  // What the memory answered to the address presented in the cycle before.
  reg fetch_q = 1'b0;
  reg seen = 1'b0;
  reg [31:0] seen_word;
  always @(posedge clk) begin
    if (age != 2'd3) age <= age + 2'd1;
    fetch_q <= !rst && !flush && fetch;
    if (rst || flush || (done && accept)) seen <= 1'b0;
    else if (fetch && fetch_q && ready && !seen) begin
      seen <= 1'b1;
      seen_word <= word;
    end
  end

  always @(*) begin
    if (!rst) begin
      // 1. Only cm.jt and cm.jalt make the sequencer work.
      assert (active == is_jump);
      // 2. The port only reads while the stage waits, at the entry of the table, and never a denied address.
      if (fetch) assert (waiting && addr == entry && !denied);
      // 3. The jump is jalr x0 or ra with a zero immediate.
      if (active) assert (instr == (half[9:2] >= 8'd32 ? 32'h000000e7 : 32'h00000067));
      // 4. The jump leaves with the word of the table, or with the address of the entry when the fetch failed.
      if (done && !fault) assert (seen && value == seen_word);
      if (done && fault) assert (!seen && value == entry);
    end
  end

`ifdef COVER
  always @(*) begin
    cover (!rst && done && !fault);
    cover (!rst && done && fault);
    cover (!rst && active && waiting && older);
  end
`endif
endmodule
