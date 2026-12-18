// Properties of the interrupt entry in stage_ex (isa_zicsr and priv_m_interrupts on), checked on the Verilog netlist
// GHDL synthesizes. The stage is the one that decides the entry: it joins the trap unit, the CSR bank and the
// choice of the next PC, so what is proven here is what the program sees after an interrupt aborts the
// instruction in EX at cycle t (the aborted instruction is a plain ADDI, or a CSR access to mscratch, mie or
// mtvec, which can raise nothing by itself, so a trap taken on it is an interrupt):
//  1. mepc reads the address of the aborted instruction, so MRET runs that very instruction (it is the first
//     one that did not complete);
//  2. mcause reads 0x80000003, 0x80000007 or 0x8000000B, and the line of that cause was high at cycle t;
//  3. mstatus reads MIE = 0 and MPIE = 1 (the interrupt was taken with MIE = 1);
//  4. the next PC of cycle t is BASE in the direct mode, and BASE with bits 5:2 replaced by the cause code (3, 7 or
//     11) in the vectored mode;
//  5. an aborted CSR access leaves the CSR it addressed as it was: the read of cycle t + 2 equals the read of t;
//  6. an ECALL with no line high traps with cause 11 to BASE, whatever the mode of mtvec (the vector is only for
//     interrupts).
// Cycle t + 1 is a bubble (the trap flushes ID/EX), and cycle t + 2 is a CSR read (CSRRS with rs1 = x0) of the
// address the property asks about: mepc, mcause and mtval are written one cycle after the trap, from the trap
// registers of the CSR bank. No other instruction is constrained. The properties depend only on the state at t and
// t + 1, so they are proven by induction.
// Every CSR read costs one wait cycle (the value comes from a register): the pipeline holds the instruction while the
// stage asks for it (the unit_hold bit of the CSR unit), and the cycles counted above are the ones without a wait.
module props (input clk);
  (* anyseq *) wire reset, base_run, pipe_run, valid, valid_raw, retire, sel_pc4_alu, sel_rs2_imm, sel_pc_rs1;
  (* anyseq *) wire is_muldiv, is_csr, illegal, irq_sw, irq_tm, irq_ex, dc_done;
  (* anyseq *) wire [31:0] pc, pc4, rs1_val, rs2_val, imm, exmem_alu_out, memwb_alu_out, wb2_data;
  (* anyseq *) wire [4:0] rs1_idx, rd_idx, alu_op;
  (* anyseq *) wire [7:0] alu_sel;
  (* anyseq *) wire [6:0] opcode;
  (* anyseq *) wire [2:0] funct3;
  (* anyseq *) wire [7:0] fwd1, fwd2;
  wire [31:0] final_result, store_data, branch_target, jalr_target, redirect_pc, sig_cause, sig_pc;
  wire [3:0] store_mask;
  wire branch_taken, jalr_taken, trap_take, trap_sig, mret_take, fencei_inval, dc_flush;
  wire muldiv_fused;
  // One bit per execution unit (decode_pkg): 0 ALU, 1 multiply and divide, 2 CSR, 3 conditional zero, 4 FENCE.I,
  // 5 to 10 the bit manipulation units.
  wire [10:0] unit_hold, unit_drain, unit_flush;
  // The CSR instruction that waits for the registered read and the branch that waits for its condition.
  wire csr_wait = unit_hold[2] | unit_hold[0];

  // The SYSTEM classes the ID stage decodes and registers (ECALL, EBREAK, MRET, WFI, SYSTEM illegal): the decode of the
  // fields of the instruction, as stage_id writes it, so the proof sees the flags the pipeline would hand to EX.
  wire sys_system = opcode == 7'b1110011;
  wire sys_csr = sys_system && funct3 != 3'b000 && funct3 != 3'b100;
  wire sys_no_regs = funct3 == 3'b000 && rd_idx == 5'd0 && rs1_idx == 5'd0;
  wire sys_ecall = sys_system && sys_no_regs && imm[11:0] == 12'h000;
  wire sys_ebreak = sys_system && sys_no_regs && imm[11:0] == 12'h001;
  wire sys_mret = sys_system && sys_no_regs && imm[11:0] == 12'h302;
  wire sys_wfi = sys_system && sys_no_regs && imm[11:0] == 12'h105;
  wire sys_illegal = sys_system && !sys_csr && !sys_ecall && !sys_ebreak && !sys_mret && !sys_wfi;
  wire sys_fencei = opcode == 7'b0001111 && funct3 == 3'b001;
  wire [6:0] sysf = {1'b0, sys_fencei, sys_illegal, sys_wfi, sys_mret, sys_ebreak, sys_ecall};

  stage_ex dut (.i_nmi(1'b0), .i_fetch_denied(1'b0), 
    .i_hpm_events(16'h0), .i_irq_software(irq_sw), .i_irq_timer(irq_tm), .i_irq_external(irq_ex),
    .i_clk(clk), .i_rst(reset), .i_base_run(base_run), .i_pipe_run(pipe_run), .i_valid(valid), .i_retire(retire),
    .i_pc(pc), .i_pc4(pc4), .i_rs1_idx(rs1_idx), .i_rd_idx(rd_idx), .i_rs1_val(rs1_val), .i_rs2_val(rs2_val),
    .i_imm(imm), .i_sel_pc4_alu(sel_pc4_alu), .i_sel_rs2_imm(sel_rs2_imm), .i_sel_pc_rs1(sel_pc_rs1),
    .i_alu_op(alu_op), .i_alu_sel(alu_sel), .i_unit({8'b0, is_csr, is_muldiv, 1'b0}), .i_illegal(illegal),
    .i_opcode(opcode), .i_funct3(funct3), .i_sysf(sysf), .i_fwd_rs1(fwd1), .i_fwd_rs2(fwd2),
    .i_exmem_alu_out(exmem_alu_out),
    .i_memwb_alu_out(memwb_alu_out), .i_wb2_data(wb2_data), .i_dc_done(dc_done), .i_valid_raw(valid_raw),
    .i_mem_trap_take(1'b0), .i_mem_trap_cause(32'h0), .i_mem_trap_pc(32'h0), .i_mem_trap_tval(32'h0),
    .o_final_result(final_result), .o_store_data(store_data), .o_store_byte_mask(store_mask),
    .o_branch_taken(branch_taken), .o_jalr_taken(jalr_taken), .o_branch_target(branch_target),
    .o_jalr_target(jalr_target), .o_redirect_pc(redirect_pc), .o_trap_take(trap_take), .o_trap_sig(trap_sig),
    .o_trap_sig_cause(sig_cause), .o_trap_sig_pc(sig_pc), .o_mret_take(mret_take),
    .o_unit_flush(unit_flush), .o_fencei_inval(fencei_inval), .o_unit_drain(unit_drain), .o_dc_flush(dc_flush),
    .o_unit_hold(unit_hold), .o_muldiv_fused(muldiv_fused));

  localparam [6:0] SYSTEM = 7'b1110011, OP_IMM = 7'b0010011;

  reg f_past = 0;
  initial assume (reset);
  always @(*) if (f_past) assume (!reset);
  // The pipeline advances only when EX and MEM are free, and the core has no multiplier here.
  always @(*) assume (!pipe_run || base_run);
  always @(*) assume (!is_muldiv);

  // The core stalls the whole pipeline while the stage asks for the wait, and the instruction in EX stays as it is.
  always @(*) if (csr_wait) assume (!pipe_run && !base_run);
  reg p_wait = 0;
  reg [59:0] p_instr = 0;
  wire [59:0] instr = {valid, valid_raw, is_csr, illegal, sel_pc4_alu, opcode, funct3, rs1_idx, rd_idx, imm[11:0], pc[31:13]};
  always @(posedge clk) begin p_wait <= csr_wait && !reset; p_instr <= instr; end
  always @(*) if (f_past && p_wait && !reset) assume (instr == p_instr);

  // What the previous cycle (t) was.
  reg p_reset = 1, p_take = 0, p_irq_sw = 0, p_irq_tm = 0, p_irq_ex = 0;
  reg p_plain = 0, p_csrw = 0, p_ecall = 0;
  reg [31:0] p_pc = 0, p_redirect = 0, p_final = 0;
  reg [11:0] p_addr = 0;
  // What cycle t was, seen from cycle t + 2.
  reg pp_reset = 1, pp_take = 0, pp_irq_sw = 0, pp_irq_tm = 0, pp_irq_ex = 0;
  reg pp_plain = 0, pp_csrw = 0, pp_ecall = 0;
  reg [31:0] pp_pc = 0, pp_redirect = 0, pp_final = 0;
  reg [11:0] pp_addr = 0;

  wire csr_op = is_csr && opcode == SYSTEM && funct3 != 3'b000 && funct3 != 3'b100;
  wire csr_target = imm[11:0] == 12'h340 || imm[11:0] == 12'h304 || imm[11:0] == 12'h305;
  wire plain_now = valid && pipe_run && opcode == OP_IMM && !is_csr && !illegal && !sel_pc4_alu;
  wire csrw_now = valid && pipe_run && csr_op && csr_target && !illegal && !sel_pc4_alu && p_wait;

  wire ecall_now = valid && pipe_run && opcode == SYSTEM && funct3 == 3'b000 && rd_idx == 5'd0 &&
                   rs1_idx == 5'd0 && imm[11:0] == 12'h000 && !illegal && !is_csr && !sel_pc4_alu;
  // An ECALL is looked at with every line low, so that the trap it takes is its own.
  always @(*) if (ecall_now) assume (!irq_sw && !irq_tm && !irq_ex);

  always @(posedge clk) begin
    f_past <= 1;
    if (!csr_wait) begin
    pp_reset <= p_reset; pp_take <= p_take; pp_ecall <= p_ecall; pp_plain <= p_plain; pp_csrw <= p_csrw;
    pp_irq_sw <= p_irq_sw; pp_irq_tm <= p_irq_tm; pp_irq_ex <= p_irq_ex;
    pp_pc <= p_pc; pp_redirect <= p_redirect; pp_final <= p_final; pp_addr <= p_addr;
    p_reset <= reset;
    p_ecall <= ecall_now;
    p_take <= trap_take;
    p_irq_sw <= irq_sw; p_irq_tm <= irq_tm; p_irq_ex <= irq_ex;
    p_plain <= plain_now;
    p_csrw <= csrw_now;
    p_pc <= pc; p_redirect <= redirect_pc; p_final <= final_result; p_addr <= imm[11:0];
    end
  end

  // The registers clear while reset is high, so a trap seen in a reset cycle changes nothing.
  wire live = f_past && !p_reset && !pp_reset;
  wire after_plain = live && pp_take && pp_plain;
  wire after_csrw = live && pp_take && pp_csrw;
  wire after_ecall = live && pp_take && pp_ecall;
  // Cycle t + 1, the one after a trap, holds a bubble.
  reg p_cycle_take = 0;
  always @(posedge clk) p_cycle_take <= trap_take;
  always @(*) if (p_cycle_take) assume (!valid && !valid_raw);

  // Cycle t + 1 reads a CSR: the one the aborted access addressed, or one of the four the properties ask about.
  wire read_form = valid && valid_raw && ((pipe_run && base_run) || csr_wait) && is_csr && opcode == SYSTEM &&
                   funct3 == 3'b010 && rs1_idx == 5'd0 && !illegal && !sel_pc4_alu;
  wire read_asked = imm[11:0] == 12'h341 || imm[11:0] == 12'h342 || imm[11:0] == 12'h300 || imm[11:0] == 12'h305;
  always @(*) begin
    if (after_plain) assume (read_form && read_asked);
    if (after_csrw) assume (read_form && imm[11:0] == pp_addr);
    if (after_ecall) assume (read_form && (imm[11:0] == 12'h305 || imm[11:0] == 12'h342));
  end

  wire [3:0] code = final_result[3:0];

  always @(*) if (f_past && !reset && !csr_wait) begin
    if (after_plain && imm[11:0] == 12'h341) assert (final_result == {pp_pc[31:2], 2'b00});
    if (after_plain && imm[11:0] == 12'h342) begin
      assert (final_result[31] && final_result[30:4] == 27'h0);
      assert (code == 4'd3 || code == 4'd7 || code == 4'd11);
      if (code == 4'd3) assert (pp_irq_sw);
      if (code == 4'd7) assert (pp_irq_tm);
      if (code == 4'd11) assert (pp_irq_ex);
    end
    if (after_plain && imm[11:0] == 12'h300) assert (!final_result[3] && final_result[7]);
    if (after_plain && imm[11:0] == 12'h305) begin
      if (!final_result[0]) assert (pp_redirect == {final_result[31:2], 2'b00});
      if (final_result[0]) begin
        assert (pp_redirect[31:6] == final_result[31:6] && pp_redirect[1:0] == 2'b00);
        assert (pp_redirect[5:2] == 4'd3 || pp_redirect[5:2] == 4'd7 || pp_redirect[5:2] == 4'd11);
      end
    end
    if (after_csrw) assert (final_result == pp_final);
    if (after_ecall && imm[11:0] == 12'h305) assert (pp_redirect == {final_result[31:2], 2'b00});
    if (after_ecall && imm[11:0] == 12'h342) assert (final_result == 32'd11);
  end

`ifdef COVER
  always @(*) if (f_past && !reset && !csr_wait) begin
    cover (after_plain && imm[11:0] == 12'h341);
    cover (after_plain && imm[11:0] == 12'h342 && code == 4'd11);
    cover (after_plain && imm[11:0] == 12'h305 && final_result[0]);
    cover (after_csrw && pp_addr == 12'h304);
    cover (after_csrw && pp_addr == 12'h305);
    cover (after_csrw && pp_addr == 12'h340);
    cover (after_ecall && imm[11:0] == 12'h305 && final_result[0]);
    cover (after_ecall && imm[11:0] == 12'h342);
  end
`endif
endmodule
