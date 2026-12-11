// rtl/dc/dc_pe.sv -- one GenASM-DC processing element of the linear cyclic array (dc_array).
//
// PE X computes error level d = pass * NUM_PE + X for one text character per token. Equations:
// docs/spec/dump_format.md section 3.1, on 64-bit words, nothing masked above bit m-1:
//
//   d = 0:   R[0] = (oldR[0] << 1) | PM
//   d > 0:   R[d] = oldR[d-1] & (oldR[d-1] << 1) & (R[d-1] << 1) & ((oldR[d] << 1) | PM)
//
// where oldR[x] is R[x] of the previous text character (i+1). The PE before this one supplies
// R[d-1] of this character (in_r) and of the previous one (in_old) from its two registers r_q
// and old_q, so level d works one cycle behind level d-1 (spec section 8.1).
//
// Tokens (spec section 8.1). A token is one text character i travelling down the array with its
// bitmask PM[text[i]] and the task's constants. There is no stall: in_valid = 0 is a bubble and
// changes nothing. The first token of a pass (in_first, i = n-1) takes the start value of level d
// as its oldR[d] instead of r_q, so R and oldR need no reset (D-002 allows that: they are loaded
// before they are used, also after a core-only reset):
//   in_mode = DC_FILTER: all ones << d (genasm_filter.c, dump_format 3.4); 0 for d >= 64
//   in_mode = DC_WINDOW: all ones (the aligner's DC of one window)
//
// Levels above in_dmax are not computed (r_q and old_q hold, to save power); the bitmask is only
// forwarded while the next level is computed. Whether this PE and the next compute is decided one
// PE ahead and arrives as in_act / in_act1 (registers of the previous PE), so the enable of the
// 128 R registers comes straight from a register (the PE's most heavily loaded net).
//
// Hit detection (spec section 8.1). On the last token (in_last, i = 0) the PE also tests level
// d-1, whose final R[d-1] is in_r: a 0 at bit m-1 (in_msb) is a hit. found/ed travel with the
// token, so the first hit, the lowest level, wins. Level d-1 is tested here rather than level d
// in the PE before, so the 64:1 bit select starts at a register. dc_array tests the last PE's
// level after the array.
//
// Timing: every input comes from a register of the previous PE (or dc_ctrl for PE 0). The PE's
// logic is the shift/AND/OR of the equations, a 2:1 start-value mux and the register enable.
//
// With PASSES = 1 the level d = X is a constant, so the start value and the level comparisons
// reduce to constants and wires in synthesis.

module dc_pe
  import genasm_pkg::*;
#(
  parameter int X      = 0,                          // position in the array, 0 .. NUM_PE-1
  parameter int NUM_PE = genasm_pkg::NUM_PE,
  parameter int PASSES = 1,                          // passes the array supports (dc_array)
  parameter int D_W    = $clog2(NUM_PE * PASSES),    // width of a level number
  parameter int P_W    = (PASSES > 1) ? $clog2(PASSES) : 1,
  parameter int MSB_W  = $clog2(WORD)
) (
  input  logic             clk,
  input  logic             rst_n,     // asynchronous, active low; resets out_valid only
  // token in, from the previous PE
  input  logic             in_valid,
  input  logic             in_act,    // compute this level: in_valid && d <= in_dmax
  input  logic             in_act1,   // the next PE computes: in_valid && d+1 <= in_dmax
  input  logic             in_first,  // first token of the pass: text index i = n-1
  input  logic             in_last,   // last token of the pass: i = 0
  input  logic             in_mode,   // DC_FILTER or DC_WINDOW
  input  logic [P_W-1:0]   in_pass,   // 0 unless PASSES > 1
  input  logic [D_W-1:0]   in_dmax,   // highest level to compute
  input  logic [MSB_W-1:0] in_msb,    // m - 1: the bit tested for a hit
  input  bv_t              in_pm,     // PM[text[i]]
  input  bv_t              in_r,      // R[d-1] of character i
  input  bv_t              in_old,    // R[d-1] of character i+1 (start value of d-1 if in_first)
  input  logic             in_found,  // a level below d-1 hit (last token only)
  input  logic [D_W-1:0]   in_ed,     // that level
  // token out, to the next PE
  output logic             out_valid,
  output logic             out_act,
  output logic             out_act1,
  output logic             out_first,
  output logic             out_last,
  output logic             out_mode,
  output logic [P_W-1:0]   out_pass,
  output logic [D_W-1:0]   out_dmax,
  output logic [MSB_W-1:0] out_msb,
  output bv_t              out_pm,
  output bv_t              out_r,     // R[d] of character i
  output bv_t              out_old,   // R[d] of character i+1
  output logic             out_found,
  output logic [D_W-1:0]   out_ed
);

  // ---------------------------------------------------------------- level of this token
  logic [D_W-1:0] d;
  if (PASSES > 1) begin : g_multi
    assign d = D_W'(in_pass) * D_W'(NUM_PE) + D_W'(X);
  end else begin : g_single
    assign d = D_W'(X);
  end

  logic active;       // compute level d for this token
  logic next_active;  // the next PE computes level d+1 (forward the bitmask)
  logic act2;         // the PE after the next computes level d+2
  logic level0;
  assign active      = in_act;
  assign next_active = in_act1;
  assign act2        = in_valid && (int'(d) + 2 <= int'(in_dmax));
  assign level0      = (d == '0);

  // ---------------------------------------------------------------- start value
  bv_t start;
  always_comb begin
    if (in_mode == DC_WINDOW)      start = '1;
    else if (int'(d) >= WORD)      start = '0;
    else                           start = {WORD{1'b1}} << d;
  end

  // ---------------------------------------------------------------- R[d]
  bv_t r_q, old_q;
  bv_t own_old, mvec, dsi, r_new;

  assign own_old = in_first ? start : r_q;                  // oldR[d]
  assign mvec    = (own_old << 1) | in_pm;                 // M
  assign dsi     = level0 ? '1 : (in_old & (in_old << 1) & (in_r << 1));  // D & S & I
  assign r_new   = dsi & mvec;

  always_ff @(posedge clk) begin
    if (active) begin
      r_q   <= r_new;
      old_q <= own_old;
    end
  end

  // ---------------------------------------------------------------- hit test of level d-1
  logic chk;
  assign chk = in_valid && in_last && (d != '0) && (D_W'(d - 1'b1) <= in_dmax) && !in_r[in_msb];

  // ---------------------------------------------------------------- token registers
  logic             valid_q, act_q, act1_q, first_q, last_q, mode_q, found_q;
  logic [P_W-1:0]   pass_q;
  logic [D_W-1:0]   dmax_q, ed_q;
  logic [MSB_W-1:0] msb_q;
  bv_t              pm_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_q <= 1'b0;
      act_q   <= 1'b0;
      act1_q  <= 1'b0;
    end else begin
      valid_q <= in_valid;
      act_q   <= in_act1;
      act1_q  <= act2;
    end
  end

  always_ff @(posedge clk) begin
    if (in_valid) begin
      first_q <= in_first;
      last_q  <= in_last;
      mode_q  <= in_mode;
      pass_q  <= in_pass;
      dmax_q  <= in_dmax;
      msb_q   <= in_msb;
      found_q <= in_found | chk;
      ed_q    <= in_found ? in_ed : D_W'(d - 1'b1);
    end
    if (next_active) pm_q <= in_pm;
  end

  assign out_valid = valid_q;
  assign out_act   = act_q;
  assign out_act1  = act1_q;
  assign out_first = first_q;
  assign out_last  = last_q;
  assign out_mode  = mode_q;
  assign out_pass  = pass_q;
  assign out_dmax  = dmax_q;
  assign out_msb   = msb_q;
  assign out_pm    = pm_q;
  assign out_r     = r_q;
  assign out_old   = old_q;
  assign out_found = found_q;
  assign out_ed    = ed_q;

endmodule
