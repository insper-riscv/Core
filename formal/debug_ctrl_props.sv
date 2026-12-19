// Properties of debug_ctrl: the hart enters Debug Mode only by i_enter and leaves it only by a resume or a reset,
// the Debug Module has one instruction in flight at most, and a step or a halt request raises a halt.
module props (input clk);
  (* anyseq *) wire reset, haltreq, resumereq, resethaltreq, ackhavereset, instr_valid, dret, ebreak;
  (* anyseq *) wire ifid_ready, ex_leave, mem_leave, enter, exc, step, step_done;
  wire mode, halt, halt_first, irq_block, resume, halted, running, resumeack, havereset, ready, done, err, inject;
  wire [2:0] cause;

  debug_ctrl dut (.i_clk(clk), .i_rst(reset), .i_haltreq(haltreq), .i_resumereq(resumereq),
    .i_resethaltreq(resethaltreq), .i_ackhavereset(ackhavereset), .i_instr_valid(instr_valid), .i_dret(dret),
    .i_ebreak(ebreak), .i_ifid_ready(ifid_ready), .i_ex_leave(ex_leave), .i_mem_leave(mem_leave), .i_enter(enter),
    .i_exc(exc), .i_step(step), .i_step_done(step_done), .o_mode(mode), .o_halt(halt), .o_cause(cause),
    .o_halt_first(halt_first),
    .o_irq_block(irq_block), .o_resume(resume), .o_halted(halted), .o_running(running), .o_resumeack(resumeack),
    .o_havereset(havereset), .o_instr_ready(ready), .o_instr_done(done), .o_instr_err(err), .o_inject(inject));

  initial assume (reset);
  // The pipeline only raises an entry for an instruction outside Debug Mode.
  always @(*) assume (!(enter && mode));

  reg f_past = 0, p_reset = 1, p_haltreq = 0, p_resume = 0, p_enter = 0, p_mode = 0, p_step = 0, p_step_done = 0;
  reg p_ack = 0, p_havereset = 0, f_busy = 0;
  always @(posedge clk) begin
    f_past <= 1;
    p_reset <= reset; p_haltreq <= haltreq; p_resume <= resume; p_enter <= enter; p_mode <= mode;
    p_step <= step; p_step_done <= step_done; p_ack <= ackhavereset; p_havereset <= havereset;
    if (reset) f_busy <= 0;
    else if (inject) f_busy <= 1;
    else if (done) f_busy <= 0;
  end

  always @(*) if (f_past) begin
    assert (halted == mode);
    assert (running == (!mode && !reset));
    if (mode) assert (!halt && !irq_block);
    if (halt_first) assert (halt);
    if (ready) assert (mode);
    if (inject) assert (ready && instr_valid && !dret && !ebreak && ifid_ready);
    if (resume) assert (mode && (dret || !instr_valid));
    if (f_busy && !done) assert (!inject && !ready && !resume);
    if (err) assert (done);
    if (p_reset) assert (!mode && havereset);
    if (!p_reset && p_enter) assert (mode);
    if (!p_reset && !p_enter && !p_mode) assert (!mode);
    if (!p_reset && p_mode && !p_resume) assert (mode);
    if (!p_reset && p_resume) assert (!mode && resumeack);
    if (!p_reset && p_haltreq && !mode) assert (halt);
    if (!p_reset && !p_enter && !p_mode && p_step_done && p_step) assert (halt && halt_first);
    if (!p_reset && p_havereset && !p_ack) assert (havereset);
    if (!p_reset && p_ack) assert (!havereset);
  end

`ifdef COVER
  always @(*) begin
    cover (f_past && resumeack);
    cover (f_past && done && !err && mode);
    cover (f_past && done && err);
    cover (f_past && halt && cause == 3'b101);
    cover (f_past && halt && cause == 3'b100);
  end
`endif
endmodule
