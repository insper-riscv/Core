// Properties of trace_pipe, checked on the Verilog netlist GHDL synthesizes, bounded from reset.
// A reference model keeps the instruction word of ID/EX, EX/MEM and MEM/WB with the enables of those registers,
// the mark that a taken trap arms for the next instruction that leaves EX, and the exception that travels to WB.
// o_trap is one cycle long: an EX exception raises it when its data arrives in WB, and a MEM exception at once,
// even with the pipeline stopped.
module props (input clk);
  (* anyseq *) wire reset, idex_en, exmem_en, retire, ex_trap, trap_enter, mem_trap;
  (* anyseq *) wire [31:0] insn, pc_next, vector;
  wire [31:0] wb_insn, wb_pc_next;
  wire wb_intr, o_trap;

  trace_pipe dut (.i_clk(clk), .i_rst(reset), .i_idex_en(idex_en), .i_exmem_en(exmem_en), .i_id_insn(insn),
    .i_id_pc(32'd0), .i_id_rs1_addr(5'd0), .i_id_rs2_addr(5'd0), .i_ex_rs1_data(32'd0), .i_ex_rs2_data(32'd0),
    .i_ex_pc_next(pc_next), .i_ex_ea(32'd0), .i_ex_wdata(32'd0), .i_ex_wmask(4'd0), .i_ex_retire(retire),
    .i_ex_trap(ex_trap), .i_trap_enter(trap_enter), .i_mem_trap(mem_trap), .i_trap_vector(vector),
    .\o_wb[insn] (wb_insn), .\o_wb[pc_next] (wb_pc_next), .\o_wb[intr] (wb_intr), .o_trap(o_trap));

  // The first clock is a reset, as on the board.
  initial assume (reset);

  reg f_past = 0;
  reg [31:0] m_ex = 0, m_mem = 0, m_wb = 0, m_mem_next = 0, m_wb_next = 0;
  reg m_armed = 0, m_mem_intr = 0, m_wb_intr = 0, m_mem_trap = 0, m_wb_trap = 0;
  always @(posedge clk) begin
    f_past <= 1;
    if (idex_en) m_ex <= insn;
    if (exmem_en) begin
      m_mem <= m_ex;
      m_mem_next <= pc_next;
      m_mem_intr <= m_armed;
    end
    if (exmem_en || mem_trap) begin
      m_wb <= m_mem;
      m_wb_next <= mem_trap ? vector : m_mem_next;
      m_wb_intr <= m_mem_intr;
    end
    if (reset) begin
      m_armed <= 0; m_mem_trap <= 0; m_wb_trap <= 0;
    end else begin
      if (trap_enter) m_armed <= 1;
      else if (retire || ex_trap) m_armed <= 0;
      if (exmem_en) m_mem_trap <= ex_trap;
      m_wb_trap <= mem_trap || (m_mem_trap && exmem_en);
    end
  end

  always @(posedge clk) if (f_past) begin
    // 1. The data in WB is the instruction of MEM/WB, with its mark and its next pc.
    assert (wb_insn == m_wb);
    assert (wb_intr == m_wb_intr);
    assert (wb_pc_next == m_wb_next);
    // 2. The exception pulse follows the model.
    assert (o_trap == m_wb_trap);
  end

`ifdef COVER
  always @(posedge clk) if (f_past && !reset) begin
    cover (o_trap && !exmem_en);
    cover (o_trap && wb_insn != 32'd0);
    cover (wb_intr);
    cover (m_mem_trap && !exmem_en);
  end
`endif
endmodule
