// Properties of the bit manipulation path (decode_hub, extender_imm and bitmanip_units, combinational), checked on
// the Verilog netlist GHDL synthesizes. The model is the bit manipulation chapter of the unprivileged manual for
// RV32: for any 32-bit word and any operands, the path claims exactly the encodings of the enabled extensions and
// gives the result of the instruction. The defines say which extensions the netlist has: HAS_ZBA, HAS_ZBB,
// HAS_ZBS, HAS_ZBC, HAS_ZBKB, HAS_ZBKC and HAS_ZBKX.
module props (input clk);
  (* anyseq *) wire [31:0] instr, rs1, rs2;
  wire claim, we_reg, uses_rs2, own_unit;
  wire [31:0] result;

  bitmanip_wrap dut (.i_instr(instr), .i_rs1(rs1), .i_rs2(rs2), .o_claim(claim), .o_we_reg(we_reg),
    .o_uses_rs2(uses_rs2), .o_own_unit(own_unit), .o_result(result));

  wire [6:0] opcode = instr[6:0], funct7 = instr[31:25];
  wire [2:0] funct3 = instr[14:12];
  wire [4:0] field = instr[24:20];
  wire [11:0] imm12 = instr[31:20];
  wire op = opcode == 7'b0110011, opi = opcode == 7'b0010011;

`ifdef HAS_ZBA
  localparam ZBA = 1'b1;
`else
  localparam ZBA = 1'b0;
`endif
`ifdef HAS_ZBB
  localparam ZBB = 1'b1;
`else
  localparam ZBB = 1'b0;
`endif
`ifdef HAS_ZBS
  localparam ZBS = 1'b1;
`else
  localparam ZBS = 1'b0;
`endif
`ifdef HAS_ZBC
  localparam ZBC = 1'b1;
`else
  localparam ZBC = 1'b0;
`endif
`ifdef HAS_ZBKB
  localparam ZBKB = 1'b1;
`else
  localparam ZBKB = 1'b0;
`endif
`ifdef HAS_ZBKC
  localparam ZBKC = 1'b1;
`else
  localparam ZBKC = 1'b0;
`endif
`ifdef HAS_ZBKX
  localparam ZBKX = 1'b1;
`else
  localparam ZBKX = 1'b0;
`endif

  // Second operand: rs2, or the shift amount of the immediate forms.
  wire [31:0] b = opi ? {27'b0, field} : rs2;
  wire [4:0] n = b[4:0];

  // Zba
  wire sh1 = ZBA && op && funct7 == 7'h10 && funct3 == 3'd2;
  wire sh2 = ZBA && op && funct7 == 7'h10 && funct3 == 3'd4;
  wire sh3 = ZBA && op && funct7 == 7'h10 && funct3 == 3'd6;
  // Shared by Zbb and Zbkb
  wire shared = ZBB || ZBKB;
  wire andn = shared && op && funct7 == 7'h20 && funct3 == 3'd7;
  wire orn  = shared && op && funct7 == 7'h20 && funct3 == 3'd6;
  wire xnr  = shared && op && funct7 == 7'h20 && funct3 == 3'd4;
  wire rol  = shared && op && funct7 == 7'h30 && funct3 == 3'd1;
  wire ror  = shared && (op || opi) && funct7 == 7'h30 && funct3 == 3'd5;
  wire rev8 = shared && opi && imm12 == 12'h698 && funct3 == 3'd5;
  // Zbb
  wire unary = ZBB && opi && funct7 == 7'h30 && funct3 == 3'd1;
  wire clz   = unary && field == 5'd0;
  wire ctz   = unary && field == 5'd1;
  wire cpop  = unary && field == 5'd2;
  wire sextb = unary && field == 5'd4;
  wire sexth = unary && field == 5'd5;
  wire zexth = ZBB && !ZBKB && op && funct7 == 7'h04 && funct3 == 3'd4 && field == 5'd0;
  wire orcb  = ZBB && opi && imm12 == 12'h287 && funct3 == 3'd5;
  wire mm    = ZBB && op && funct7 == 7'h05 && funct3[2];
  // Zbkb
  wire brev8 = ZBKB && opi && imm12 == 12'h687 && funct3 == 3'd5;
  wire pack  = ZBKB && op && funct7 == 7'h04 && funct3 == 3'd4;
  wire packh = ZBKB && op && funct7 == 7'h04 && funct3 == 3'd7;
  wire zip   = ZBKB && opi && imm12 == 12'h08F && funct3 == 3'd1;
  wire unzip = ZBKB && opi && imm12 == 12'h08F && funct3 == 3'd5;
  // Zbs
  wire bclr = ZBS && (op || opi) && funct7 == 7'h24 && funct3 == 3'd1;
  wire bext = ZBS && (op || opi) && funct7 == 7'h24 && funct3 == 3'd5;
  wire binv = ZBS && (op || opi) && funct7 == 7'h34 && funct3 == 3'd1;
  wire bset = ZBS && (op || opi) && funct7 == 7'h14 && funct3 == 3'd1;
  // Zbc and Zbkc
  wire clmul  = (ZBC || ZBKC) && op && funct7 == 7'h05 && funct3 == 3'd1;
  wire clmulr = ZBC && op && funct7 == 7'h05 && funct3 == 3'd2;
  wire clmulh = (ZBC || ZBKC) && op && funct7 == 7'h05 && funct3 == 3'd3;
  // Zbkx
  wire xp4 = ZBKX && op && funct7 == 7'h14 && funct3 == 3'd2;
  wire xp8 = ZBKX && op && funct7 == 7'h14 && funct3 == 3'd4;

  wire zbb_only = clz | ctz | cpop | sextb | sexth | zexth | orcb | mm;
  wire shared_op = andn | orn | xnr | rol | ror | rev8;
  wire zbkb_only = brev8 | pack | packh | zip | unzip;
  wire known = sh1 | sh2 | sh3 | shared_op | zbb_only | zbkb_only | bclr | bext | binv | bset | clmul | clmulr
               | clmulh | xp4 | xp8;

  // Reference results.
  integer i;
  reg [5:0] lead, trail, ones;
  reg [63:0] product;
  reg [31:0] orc, br, zp, uz, x4, x8;
  always @(*) begin
    lead = 6'd32;
    trail = 6'd32;
    ones = 6'd0;
    product = 64'd0;
    for (i = 0; i < 32; i = i + 1) begin
      if (rs1[i]) lead = 31 - i;
      if (rs1[31 - i]) trail = 31 - i;
      ones = ones + {5'd0, rs1[i]};
      // One partial product per step over the same bits the unit accumulates: a model written another way
      // (a shift of the whole 64-bit word) leaves yices a parity equivalence it does not finish.
      product[i +: 32] = product[i +: 32] ^ (rs1 & {32{rs2[i]}});
    end
    for (i = 0; i < 4; i = i + 1) begin
      orc[8 * i +: 8] = rs1[8 * i +: 8] == 8'h00 ? 8'h00 : 8'hFF;
      br[8 * i +: 8] = {rs1[8 * i + 0], rs1[8 * i + 1], rs1[8 * i + 2], rs1[8 * i + 3], rs1[8 * i + 4],
                        rs1[8 * i + 5], rs1[8 * i + 6], rs1[8 * i + 7]};
      x8[8 * i +: 8] = rs2[8 * i +: 8] < 8'd4 ? rs1[8 * rs2[8 * i +: 2] +: 8] : 8'h00;
    end
    for (i = 0; i < 8; i = i + 1)
      x4[4 * i +: 4] = rs2[4 * i +: 4] < 4'd8 ? rs1[4 * rs2[4 * i +: 3] +: 4] : 4'h0;
    for (i = 0; i < 16; i = i + 1) begin
      zp[2 * i] = rs1[i];
      zp[2 * i + 1] = rs1[i + 16];
      uz[i] = rs1[2 * i];
      uz[i + 16] = rs1[2 * i + 1];
    end
  end

  wire less_s = $signed(rs1) < $signed(rs2);
  wire less_u = rs1 < rs2;
  wire [31:0] minmax = funct3[1:0] == 2'b00 ? (less_s ? rs1 : rs2) :
                       funct3[1:0] == 2'b01 ? (less_u ? rs1 : rs2) :
                       funct3[1:0] == 2'b10 ? (less_s ? rs2 : rs1) : (less_u ? rs2 : rs1);
  wire [31:0] rolled = (rs1 << n) | (rs1 >> (6'd32 - {1'b0, n}));
  wire [31:0] rorred = (rs1 >> n) | (rs1 << (6'd32 - {1'b0, n}));
  wire [31:0] one = 32'd1 << n;

  always @(*) begin
    // 1. The claim is exactly the encodings of the enabled extensions.
    assert (claim == known);
    // 2. A claimed instruction writes rd with the result of its own unit, and only the register forms
    //    (the OP opcode) read rs2.
    if (known) assert (we_reg && own_unit);
    if (known) assert (uses_rs2 == op);
    // 3. Outside the set the result is zero, so it never disturbs the result of the EX stage.
    if (!known) assert (result == 32'd0);
    // 4. Results.
    if (sh1) assert (result == {rs1[30:0], 1'b0} + rs2);
    if (sh2) assert (result == {rs1[29:0], 2'b0} + rs2);
    if (sh3) assert (result == {rs1[28:0], 3'b0} + rs2);
    if (andn) assert (result == (rs1 & ~rs2));
    if (orn) assert (result == (rs1 | ~rs2));
    if (xnr) assert (result == ~(rs1 ^ rs2));
    if (rol) assert (result == rolled);
    if (ror) assert (result == rorred);
    if (rev8) assert (result == {rs1[7:0], rs1[15:8], rs1[23:16], rs1[31:24]});
    if (clz) assert (result == {26'd0, lead});
    if (ctz) assert (result == {26'd0, trail});
    if (cpop) assert (result == {26'd0, ones});
    if (sextb) assert (result == {{24{rs1[7]}}, rs1[7:0]});
    if (sexth) assert (result == {{16{rs1[15]}}, rs1[15:0]});
    if (zexth) assert (result == {16'd0, rs1[15:0]});
    if (orcb) assert (result == orc);
    if (mm) assert (result == minmax);
    if (brev8) assert (result == br);
    if (pack) assert (result == {rs2[15:0], rs1[15:0]});
    if (packh) assert (result == {16'd0, rs2[7:0], rs1[7:0]});
    if (zip) assert (result == zp);
    if (unzip) assert (result == uz);
    if (bclr) assert (result == (rs1 & ~one));
    if (bext) assert (result == {31'd0, rs1[n]});
    if (binv) assert (result == (rs1 ^ one));
    if (bset) assert (result == (rs1 | one));
    if (clmul) assert (result == product[31:0]);
    if (clmulr) assert (result == product[62:31]);
    if (clmulh) assert (result == product[63:32]);
    if (xp4) assert (result == x4);
    if (xp8) assert (result == x8);
  end

`ifdef COVER
  always @(*) begin
    cover (!claim);
    // only Zbb, Zbkb and Zbs have immediate forms
    cover (claim && (opi || !(ZBB || ZBKB || ZBS)));
    cover (claim && op && rs1 != 32'd0 && result != 32'd0);
`ifdef HAS_ZBB
    cover (clz && rs1 == 32'd0);
    cover (mm && funct3 == 3'd4 && rs1[31] && !rs2[31]);
`endif
`ifdef HAS_ZBKB
    cover (pack && field == 5'd0);
`endif
`ifdef HAS_ZBKC
    cover (clmulh && result != 32'd0);
`endif
  end
`endif
endmodule
