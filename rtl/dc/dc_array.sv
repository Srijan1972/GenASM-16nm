// rtl/dc/dc_array.sv -- the linear cyclic GenASM-DC array: NUM_PE dc_pe in a chain.
//
// Schedule (spec section 8.1, plan section 2): one text character enters PE 0 per cycle, in the
// order i = n-1 .. 0. PE x computes level d = pass * NUM_PE + x, one cycle behind PE x-1, and
// forwards R[d] and oldR[d] to PE x+1 through its two registers. Bubbles (in_valid = 0) are
// allowed anywhere; nothing stalls.
//
// Passes. The levels to compute are 0 .. in_dmax. If in_dmax < NUM_PE one pass computes them
// all; this is always the case in the chip: dc_ctrl never needs more than PAT_MAX = 64 levels
// (the level-m rule, spec section 8.1), and NUM_PE = 64. With fewer PEs (P&R experiments, unit
// tests) the user of the array runs the text through it again for pass 1, 2, ...: it stores
// out_r of every token of pass p and feeds it back as in_r of pass p+1, with in_old = the stored
// value of the previous character (the start value of level (p+1)*NUM_PE - 1 for the first one),
// and in_found/in_ed = out_found/out_ed of pass p's last token. PASSES sets how many passes the
// level arithmetic supports (the default is enough for PAT_MAX levels).
//
// Result. One cycle after the last token (i = 0) leaves PE NUM_PE-1, res_valid is 1 for one cycle
// with the lowest level d <= in_dmax whose final R[d] has a 0 at bit m-1 (res_found, res_ed). The
// PEs test level d-1 on the last token (dc_pe.sv); the stage below tests the last PE's own level.
// dc_ctrl turns this into the task result (the level-m rule).
//
// Unit tests read R[d] of every (i, d) from the PEs' registers: g_pe[x].u_pe.r_q holds R[d] of the
// token in g_pe[x].u_pe's output registers (out_valid = 1).
//
// Hierarchy: g_pe[x].u_pe is PE x. In the M1/M2 floorplan PE x sits in tile x (D-010).

module dc_array
  import genasm_pkg::*;
#(
  parameter int NUM_PE = genasm_pkg::NUM_PE,
  parameter int PASSES = (PAT_MAX + NUM_PE - 1) / NUM_PE,
  parameter int D_W    = $clog2(NUM_PE * PASSES),
  parameter int P_W    = (PASSES > 1) ? $clog2(PASSES) : 1,
  parameter int MSB_W  = $clog2(WORD)
) (
  input  logic             clk,
  input  logic             rst_n,      // asynchronous, active low (valid flags only)
  // token in (PE 0); see dc_pe.sv for the fields
  input  logic             in_valid,
  input  logic             in_first,
  input  logic             in_last,
  input  logic             in_mode,
  input  logic [P_W-1:0]   in_pass,
  input  logic [D_W-1:0]   in_dmax,
  input  logic [MSB_W-1:0] in_msb,
  input  bv_t              in_pm,
  input  bv_t              in_r,       // pass > 0 only: R[pass*NUM_PE - 1] of character i
  input  bv_t              in_old,     // pass > 0 only: the same of character i+1
  input  logic             in_found,   // pass > 0 only: from the previous pass
  input  logic [D_W-1:0]   in_ed,
  // token out (PE NUM_PE-1), for the next pass
  output logic             out_valid,
  output logic             out_first,
  output logic             out_last,
  output logic [P_W-1:0]   out_pass,
  output bv_t              out_r,
  output bv_t              out_old,
  output logic             out_found,
  output logic [D_W-1:0]   out_ed,
  // result of the pass
  output logic             res_valid,
  output logic             res_found,
  output logic [D_W-1:0]   res_ed
);

`ifndef SYNTHESIS
  initial begin
    if (NUM_PE < 1 || (1 << $clog2(NUM_PE)) != NUM_PE)
      $fatal(1, "dc_array %m: NUM_PE = %0d must be a power of two", NUM_PE);
  end
`endif

  // ---------------------------------------------------------------- the chain
  // Index x = the input of PE x; index NUM_PE = the output of the last PE.
  logic             c_valid [NUM_PE + 1];
  logic             c_act   [NUM_PE + 1];
  logic             c_act1  [NUM_PE + 1];
  logic             c_first [NUM_PE + 1];
  logic             c_last  [NUM_PE + 1];
  logic             c_mode  [NUM_PE + 1];
  logic [P_W-1:0]   c_pass  [NUM_PE + 1];
  logic [D_W-1:0]   c_dmax  [NUM_PE + 1];
  logic [MSB_W-1:0] c_msb   [NUM_PE + 1];
  bv_t              c_pm    [NUM_PE + 1];
  bv_t              c_r     [NUM_PE + 1];
  bv_t              c_old   [NUM_PE + 1];
  logic             c_found [NUM_PE + 1];
  logic [D_W-1:0]   c_ed    [NUM_PE + 1];

  // Which levels to compute, for PE 0 (the PEs pass it on, one PE ahead: dc_pe.sv).
  logic [D_W-1:0] d0;
  if (PASSES > 1) begin : g_d0_multi
    assign d0 = D_W'(in_pass) * D_W'(NUM_PE);
  end else begin : g_d0_single
    assign d0 = '0;
  end

  assign c_valid[0] = in_valid;
  assign c_act[0]   = in_valid && (int'(d0) <= int'(in_dmax));
  assign c_act1[0]  = in_valid && (int'(d0) + 1 <= int'(in_dmax));
  assign c_first[0] = in_first;
  assign c_last[0]  = in_last;
  assign c_mode[0]  = in_mode;
  assign c_pass[0]  = in_pass;
  assign c_dmax[0]  = in_dmax;
  assign c_msb[0]   = in_msb;
  assign c_pm[0]    = in_pm;
  assign c_r[0]     = in_r;
  assign c_old[0]   = in_old;
  assign c_found[0] = in_found;
  assign c_ed[0]    = in_ed;

  for (genvar x = 0; x < NUM_PE; x++) begin : g_pe
    dc_pe #(
      .X     (x),
      .NUM_PE(NUM_PE),
      .PASSES(PASSES),
      .D_W   (D_W),
      .P_W   (P_W),
      .MSB_W (MSB_W)
    ) u_pe (
      .clk      (clk),
      .rst_n    (rst_n),
      .in_valid (c_valid[x]),
      .in_act   (c_act[x]),
      .in_act1  (c_act1[x]),
      .in_first (c_first[x]),
      .in_last  (c_last[x]),
      .in_mode  (c_mode[x]),
      .in_pass  (c_pass[x]),
      .in_dmax  (c_dmax[x]),
      .in_msb   (c_msb[x]),
      .in_pm    (c_pm[x]),
      .in_r     (c_r[x]),
      .in_old   (c_old[x]),
      .in_found (c_found[x]),
      .in_ed    (c_ed[x]),
      .out_valid(c_valid[x + 1]),
      .out_act  (c_act[x + 1]),
      .out_act1 (c_act1[x + 1]),
      .out_first(c_first[x + 1]),
      .out_last (c_last[x + 1]),
      .out_mode (c_mode[x + 1]),
      .out_pass (c_pass[x + 1]),
      .out_dmax (c_dmax[x + 1]),
      .out_msb  (c_msb[x + 1]),
      .out_pm   (c_pm[x + 1]),
      .out_r    (c_r[x + 1]),
      .out_old  (c_old[x + 1]),
      .out_found(c_found[x + 1]),
      .out_ed   (c_ed[x + 1])
    );
  end

  assign out_valid = c_valid[NUM_PE];
  assign out_first = c_first[NUM_PE];
  assign out_last  = c_last[NUM_PE];
  assign out_pass  = c_pass[NUM_PE];
  assign out_r     = c_r[NUM_PE];
  assign out_old   = c_old[NUM_PE];
  assign out_found = c_found[NUM_PE];
  assign out_ed    = c_ed[NUM_PE];

  // ---------------------------------------------------------------- hit test of the last PE's level
  logic [D_W-1:0] d_last;
  if (PASSES > 1) begin : g_multi
    assign d_last = D_W'(c_pass[NUM_PE]) * D_W'(NUM_PE) + D_W'(NUM_PE - 1);
  end else begin : g_single
    assign d_last = D_W'(NUM_PE - 1);
  end

  logic chk_last;
  assign chk_last = c_valid[NUM_PE] && c_last[NUM_PE] && (d_last <= c_dmax[NUM_PE])
                    && !c_r[NUM_PE][c_msb[NUM_PE]];

  logic           res_valid_q, res_found_q;
  logic [D_W-1:0] res_ed_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) res_valid_q <= 1'b0;
    else        res_valid_q <= c_valid[NUM_PE] && c_last[NUM_PE];
  end

  always_ff @(posedge clk) begin
    if (c_valid[NUM_PE] && c_last[NUM_PE]) begin
      res_found_q <= c_found[NUM_PE] | chk_last;
      res_ed_q    <= c_found[NUM_PE] ? c_ed[NUM_PE] : d_last;
    end
  end

  assign res_valid = res_valid_q;
  assign res_found = res_found_q;
  assign res_ed    = res_ed_q;

endmodule
