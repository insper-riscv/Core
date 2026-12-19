// Properties of trace_retire (combinational), checked on the Verilog netlist GHDL synthesizes.
// The model is the field rules of docs/pt-br/pipeline/TRACE.md: trap and valid never together, no register or
// memory field on a trap, zero for the source an instruction does not read and for a destination nothing
// writes, and the mask and data of a load or store, word-aligned when the access fits in a word and relative
// to mem_addr when it crosses one.
module props (input clk);
  (* anyseq *) wire [31:0] insn, pc_rdata, pc_next, rs1_val, rs2_val, addr, store_data, rd_data;
  (* anyseq *) wire [4:0] rs1, rs2, rd;
  (* anyseq *) wire [3:0] store_mask;
  (* anyseq *) wire [1:0] mode;
  (* anyseq *) wire intr, retired, trap, rd_we;
  wire t_valid, t_trap, t_halt, t_intr;
  wire [1:0] t_mode, t_ixl;
  wire [4:0] t_rs1, t_rs2, t_rd;
  wire [31:0] t_insn, t_rs1_val, t_rs2_val, t_rd_val, t_pc, t_pc_next, t_addr, t_rdata, t_wdata;
  wire [3:0] t_rmask, t_wmask;

  trace_retire dut (
    .\i_wb[insn] (insn), .\i_wb[pc_rdata] (pc_rdata), .\i_wb[pc_next] (pc_next),
    .\i_wb[rs1_addr] (rs1), .\i_wb[rs2_addr] (rs2), .\i_wb[rs1_rdata] (rs1_val), .\i_wb[rs2_rdata] (rs2_val),
    .\i_wb[mem_addr] (addr), .\i_wb[mem_wdata] (store_data), .\i_wb[mem_wmask] (store_mask),
    .\i_wb[intr] (intr), .\i_wb[skip] (1'b0), .\i_wb[mode] (mode),
    .i_retired(retired), .i_trap(trap), .i_rd_we(rd_we), .i_rd_idx(rd), .i_rd_data(rd_data),
    .\o_trace[valid] (t_valid), .\o_trace[insn] (t_insn), .\o_trace[trap] (t_trap), .\o_trace[halt] (t_halt),
    .\o_trace[intr] (t_intr), .\o_trace[mode] (t_mode), .\o_trace[ixl] (t_ixl), .\o_trace[rs1_addr] (t_rs1),
    .\o_trace[rs2_addr] (t_rs2), .\o_trace[rs1_rdata] (t_rs1_val), .\o_trace[rs2_rdata] (t_rs2_val),
    .\o_trace[rd_addr] (t_rd), .\o_trace[rd_wdata] (t_rd_val), .\o_trace[pc_rdata] (t_pc),
    .\o_trace[pc_wdata] (t_pc_next), .\o_trace[mem_addr] (t_addr), .\o_trace[mem_rmask] (t_rmask),
    .\o_trace[mem_wmask] (t_wmask), .\o_trace[mem_rdata] (t_rdata), .\o_trace[mem_wdata] (t_wdata));

  wire [6:0] opcode = insn[6:0];
  wire [2:0] funct3 = insn[14:12];
  wire is_load = opcode == 7'b0000011, is_store = opcode == 7'b0100011;
  wire is_csr_reg = opcode == 7'b1110011 && !funct3[2] && funct3 != 3'b000;
  wire reads_rs2 = opcode == 7'b0110011 || opcode == 7'b1100011 || is_store;
  wire reads_rs1 = reads_rs2 || opcode == 7'b0010011 || opcode == 7'b1100111 || is_load || is_csr_reg;
  wire live = retired && !trap;
  wire writes = live && rd_we && rd != 5'd0;

  // Size in bytes, its mask and data bits, and whether the access crosses the word.
  wire [2:0] size = funct3[1:0] == 2'b00 ? 3'd1 : funct3[1:0] == 2'b01 ? 3'd2 : 3'd4;
  wire [3:0] size_mask = size == 3'd1 ? 4'b0001 : size == 3'd2 ? 4'b0011 : 4'b1111;
  wire [31:0] size_bits = {{8{size_mask[3]}}, {8{size_mask[2]}}, {8{size_mask[1]}}, {8{size_mask[0]}}};
  wire [2:0] off = {1'b0, addr[1:0]};
  wire crosses = off + size > 3'd4;

  always @(*) begin
    // 1. valid is a retirement without exception, and trap passes through.
    assert (t_valid == live);
    assert (t_trap == trap);
    assert (t_halt == 1'b0);
    // 2. With no instruction every field is zero.
    if (!retired && !trap)
      assert ({t_insn, t_intr, t_mode, t_ixl, t_rs1, t_rs2, t_rs1_val, t_rs2_val, t_rd, t_rd_val, t_pc, t_pc_next,
               t_addr, t_rmask, t_wmask, t_rdata, t_wdata} == 0);
    // 3. With an instruction, the word, the flow and the mode are the ones given.
    if (retired || trap)
      assert (t_insn == insn && t_pc == pc_rdata && t_pc_next == pc_next && t_intr == intr && t_mode == mode &&
              t_ixl == 2'b01);
    // 4. A trap carries no register and no memory field.
    if (trap) assert ({t_rs1, t_rs2, t_rs1_val, t_rs2_val, t_rd, t_rd_val, t_addr, t_rmask, t_wmask, t_rdata,
                       t_wdata} == 0);
    // 5. The sources the instruction reads, and zero for the others.
    assert (t_rs1 == (live && reads_rs1 ? rs1 : 5'd0));
    assert (t_rs1_val == (live && reads_rs1 ? rs1_val : 32'd0));
    assert (t_rs2 == (live && reads_rs2 ? rs2 : 5'd0));
    assert (t_rs2_val == (live && reads_rs2 ? rs2_val : 32'd0));
    // 6. The destination, never x0, with its value.
    assert (t_rd == (writes ? rd : 5'd0));
    assert (t_rd_val == (writes ? rd_data : 32'd0));
    // 7. Only a load or a store has an address.
    assert (t_addr == (live && (is_load || is_store) ? addr : 32'd0));
    // 8. A load: the loaded value without its extension, in its lanes.
    if (live && is_load) begin
      assert (t_wmask == 4'd0 && t_wdata == 32'd0);
      assert (t_rmask == (crosses ? size_mask : size_mask << addr[1:0]));
      assert (t_rdata == (crosses ? (rd_data & size_bits) : ((rd_data & size_bits) << {addr[1:0], 3'b000})));
    end else assert (t_rmask == 4'd0 && t_rdata == 32'd0);
    // 9. A store: what the store manager aligned, or rs2 from byte 0 when the access crosses the word.
    if (live && is_store) begin
      assert (t_wmask == (crosses ? size_mask : store_mask));
      assert (t_wdata == (crosses ? (rs2_val & size_bits) : store_data));
    end else assert (t_wmask == 4'd0 && t_wdata == 32'd0);
  end

`ifdef COVER
  always @(*) begin
    cover (live && is_load && crosses);
    cover (live && is_store && crosses);
    cover (live && is_load && size == 3'd1 && addr[1:0] == 2'b11);
    cover (live && rd_we && rd == 5'd0);
    cover (writes && is_csr_reg);
    cover (trap && !retired);
  end
`endif
endmodule
