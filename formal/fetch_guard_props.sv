// Properties of the instruction fetch permission (pmp_fetch in ID and fetch_access in EX, combinational): an
// instruction is fetched only when every word it occupies passes the PMP and the executable map, and mtval gets the
// address of the first part that fails. A 32-bit instruction at an address that is 2 mod 4 occupies two words; every
// other instruction occupies one. The reference of each word is a pmp_check and a fetch_access on the word address,
// which never splits; pmp_check is proven against the manual in pmp_check_props.sv.
module props (input clk);
  (* anyseq *) wire [31:0] pc;
  (* anyseq *) wire long_insn, priv_m;
  (* anyseq *) wire [127:0] cfg;
  (* anyseq *) wire [511:0] paddr, napot;
  wire ok;
  wire [31:0] fault_addr;
  wire [1:0] ref_pmp, ref_exec;

  wire [31:0] insn = {pc[31:1], 1'b0};
  wire [31:0] pc4 = insn + (long_insn ? 32'd4 : 32'd2);
  wire [31:0] word0 = {insn[31:2], 2'b00};
  wire [31:0] word1 = word0 + 32'd4;
  wire [31:0] word2 = word0 + 32'd8;

  fetch_guard_wrap dut (.i_pc(insn), .i_pc4(pc4), .i_word0(word0), .i_word1(word1), .i_word2(word2), .i_cfg(cfg),
    .i_paddr(paddr), .i_napot(napot), .i_priv_m(priv_m), .o_ok(ok), .o_fault_addr(fault_addr), .o_ref_pmp(ref_pmp),
    .o_ref_exec(ref_exec));

  wire two = long_insn && insn[1];
  wire first_ok = ref_pmp[0] && ref_exec[0];
  wire second_ok = !two || (ref_pmp[1] && ref_exec[1]);

  // Four entries are enough for the composition of the two words; the decision over all 16 entries is proven in
  // pmp_check_props.sv. Without the limit yices redoes that proof between the checkers and their references.
  always @(*) assume (cfg[127:32] == 96'h0);

  always @(*) begin
    // 16-bit instructions exist only with Zca, which also allows the address 2 mod 4.
    assert (ok == (first_ok && second_ok));
    if (!ok) assert (fault_addr == (first_ok ? word1 : insn));
  end

`ifdef COVER
  always @(*) begin
    cover (two && first_ok && !ref_pmp[1] && !ok);
    cover (two && first_ok && !ref_exec[1] && ref_pmp[1]);
    cover (two && !first_ok && second_ok);
    cover (two && ok && !priv_m);
    cover (!two && ok && !ref_pmp[1]);
  end
`endif
endmodule
