// verif/unit/dc_array/tb_dc_array.sv -- unit test of rtl/dc/dc_pe.sv and rtl/dc/dc_array.sv
// against the golden model, bitvector by bitvector (task L1-2; "Done when" of S1-3 and S1-4).
//
// Two arrays run the same vectors: NUM_PE = 64 (the chip: one pass) and NUM_PE = 8 (the array
// run in passes, as spec 8.1 "Passes" describes: the test sends the text again for levels
// 8..15, 16..23, ... and feeds back the last PE's R of the previous pass).
//
// For every text character i and every error level d the array computes, R[d] and oldR[d] in
// PE x's registers (g_pe[x].u_pe.r_q, .old_q, when its out_valid is 1) are compared with the
// model's DC record (w = 0, i, d) through the scoreboard, which is keyed by (i, d) and not by
// cycle, and which also reports a level the array should not compute, a value it computes
// twice and a value it never computes. The array computes levels 0 .. dmax = min(k, m - 1)
// (the level-m rule); its result (res_found, res_ed) must be the model's hit when that is at
// most dmax, and "not found" otherwise.
//
// Vectors: WINDOW tasks from genasm_dump (window 0) and FILTER tasks from genasm_filter_dump,
// including the M1 corner cases with short texts (k = 0, k = 64 and 255, ed = 63 at m = 64,
// which only the hit test after the last PE finds, ed = m, m = 1, no match), texts that end
// before the pattern (where the two start values differ) and a text of several hundred bases.
// Tokens are sent with random bubbles between them: nothing may depend on their spacing.

`include "genasm_tb_macros.svh"

module array_bench #(
  parameter int NUM_PE = 64
) (
  output bit done
);
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_pkg::bv_t;
  import genasm_tb_pkg::*;
  import genasm_dc_sb_pkg::*;

  localparam int PASSES = (64 + NUM_PE - 1) / NUM_PE;
  localparam int D_W    = $clog2(NUM_PE * PASSES);
  localparam int P_W    = (PASSES > 1) ? $clog2(PASSES) : 1;

  logic clk = 1'b0;
  always #0.5 clk = ~clk;
  logic rst_n = 1'b0;

  logic           in_valid = 1'b0, in_first = 1'b0, in_last = 1'b0, in_mode = 1'b0, in_found = 1'b0;
  logic [P_W-1:0] in_pass = '0;
  logic [D_W-1:0] in_dmax = '0, in_ed = '0;
  logic [5:0]     in_msb = '0;
  bv_t            in_pm = '0, in_r = '0, in_old = '0;
  wire            out_valid, out_first, out_last, out_found, res_valid, res_found;
  wire  [P_W-1:0] out_pass;
  wire  [D_W-1:0] out_ed, res_ed;
  bv_t            out_r, out_old;

  dc_array #(.NUM_PE(NUM_PE)) dut (
    .clk      (clk),
    .rst_n    (rst_n),
    .in_valid (in_valid),
    .in_first (in_first),
    .in_last  (in_last),
    .in_mode  (in_mode),
    .in_pass  (in_pass),
    .in_dmax  (in_dmax),
    .in_msb   (in_msb),
    .in_pm    (in_pm),
    .in_r     (in_r),
    .in_old   (in_old),
    .in_found (in_found),
    .in_ed    (in_ed),
    .out_valid(out_valid),
    .out_first(out_first),
    .out_last (out_last),
    .out_pass (out_pass),
    .out_r    (out_r),
    .out_old  (out_old),
    .out_found(out_found),
    .out_ed   (out_ed),
    .res_valid(res_valid),
    .res_found(res_found),
    .res_ed   (res_ed)
  );

  // ---------------------------------------------------------------- the task in the array
  dc_scoreboard sb;             // null between tasks
  int           cur_n, cur_dmax, cur_pass;
  int unsigned  n_values = 0, n_tasks = 0, n_passes = 0;

  // ---------------------------------------------------------------- monitors, one per PE
  // The registers hold the token PE x forwarded at the last edge: character i, level
  // d = pass * NUM_PE + x. A PE counts its tokens from the pass's first one to know i.
  for (genvar x = 0; x < NUM_PE; x++) begin : g_mon
    int idx = 0;
    always @(posedge clk) begin
      if (rst_n && sb != null && dut.g_pe[x].u_pe.out_valid === 1'b1) begin
        int d;
        if (dut.g_pe[x].u_pe.out_first === 1'b1) idx = 0;
        d = cur_pass * NUM_PE + x;
        if (d <= cur_dmax) begin
          sb.check_r_old(0, cur_n - 1 - idx, d, dut.g_pe[x].u_pe.r_q, dut.g_pe[x].u_pe.old_q);
          n_values++;
        end
        idx++;
      end
    end
  end

  // What leaves the last PE, for the next pass.
  bv_t            fb_r[$];
  logic           fb_found;
  logic [D_W-1:0] fb_ed;
  always @(posedge clk) begin
    if (rst_n && out_valid === 1'b1) begin
      fb_r.push_back(out_r);
      if (out_last === 1'b1) begin
        fb_found = out_found;
        fb_ed    = out_ed;
      end
    end
  end

  // ---------------------------------------------------------------- driver

  // One pass of one case: the text from i = n-1 down to 0, with bubbles.
  task automatic run_pass(genasm_case c, int pass, bv_t prev_r[$], logic prev_found, logic [D_W-1:0] prev_ed,
                          output logic found, output logic [D_W-1:0] ed);
    bv_t pm[4];
    bv_t start_prev;   // start value of the level below this pass's first

    pm[0] = c.pm[0].a;
    pm[1] = c.pm[0].c;
    pm[2] = c.pm[0].g;
    pm[3] = c.pm[0].t;
    start_prev = (pass == 0) ? 'x : dc_init(c.is_filter, pass * NUM_PE - 1);
    cur_pass = pass;
    fb_r.delete();

    for (int i = cur_n - 1; i >= 0; i--) begin
      while ($urandom_range(9) == 0) begin
        @(posedge clk);
        in_valid <= 1'b0;
        in_pm    <= {$urandom(), $urandom()};   // a bubble's fields must not matter
        in_first <= 1'($urandom());
        in_last  <= 1'($urandom());
      end
      @(posedge clk);
      in_valid <= 1'b1;
      in_first <= (i == cur_n - 1);
      in_last  <= (i == 0);
      in_mode  <= !c.is_filter;                 // DC_FILTER = 0, DC_WINDOW = 1
      in_pass  <= P_W'(pass);
      in_dmax  <= D_W'(cur_dmax);
      in_msb   <= 6'(c.win[0].m - 1);
      in_pm    <= pm[c.text[c.win[0].text_start + i]];
      // Pass 0 has no level below it: these inputs are unused, X shows a wrong use.
      in_r     <= (pass == 0) ? 'x : prev_r[cur_n - 1 - i];
      in_old   <= (pass == 0) ? 'x : ((i == cur_n - 1) ? start_prev : prev_r[cur_n - 2 - i]);
      in_found <= (pass == 0) ? 1'b0 : prev_found;
      in_ed    <= (pass == 0) ? '0 : prev_ed;
    end
    @(posedge clk);
    in_valid <= 1'b0;

    // the result comes one cycle after the last token leaves the last PE
    fork
      begin
        fork
          @(posedge clk iff res_valid === 1'b1);
          begin
            repeat (NUM_PE + 16) @(posedge clk);
            tb_error($sformatf("%m: %s pass %0d: no res_valid", c.name, pass));
          end
        join_any
        disable fork;
      end
    join
    found = res_found;
    ed    = res_ed;
    n_passes++;
  endtask

  task automatic run_case(genasm_case c);
    win_rec_t       w = c.win[0];
    logic           found = 1'b0;
    logic [D_W-1:0] ed = '0;
    bv_t            prev_r[$];
    int             passes;
    logic [31:0]    model_hit;

    cur_n    = int'(w.n);
    cur_dmax = (c.k < w.m) ? int'(c.k) : int'(w.m) - 1;   // min(k, m - 1), the level-m rule
    sb = new(c);
    sb.level_limit = cur_dmax;
    passes = cur_dmax / NUM_PE + 1;
    `CHECK_TRUE(passes <= PASSES);

    for (int p = 0; p < passes; p++) begin
      run_pass(c, p, prev_r, found, ed, found, ed);
      // out tokens of this pass, in the order sent: the next pass's R[d-1]
      repeat (2) @(posedge clk);
      prev_r = fb_r;
      `CHECK_EQ(prev_r.size(), cur_n);
      if (p + 1 < passes) begin
        // found/ed for the next pass come from the last PE's token, not from the result stage:
        // PE 0 of the next pass tests this pass's last level itself (dc_pe.sv)
        found = fb_found;
        ed    = fb_ed;
      end
    end

    // The array's result: the model's hit if a level the array computed has it.
    model_hit = c.is_filter ? ((c.status == 0) ? c.ed : NONE32) : w.hit_ed;
    check_count++;
    if (model_hit !== NONE32 && model_hit <= cur_dmax) begin
      if (found !== 1'b1 || ed != model_hit)
        tb_error($sformatf("%m: %s: found=%b ed=%0d, the model hits at level %0d", c.name, found, ed, model_hit));
    end else if (found !== 1'b0) begin
      tb_error($sformatf("%m: %s: found at level %0d, the model has no hit up to level %0d", c.name, ed, cur_dmax));
    end
    // window results and further windows are not this test's: only window 0's DC records
    begin
      int unsigned first_missing = sb.missing();
      // records of windows after the first are never produced here: count only window 0
      int unsigned w0 = 0, w0_seen = 0;
      foreach (c.dc[x]) if (c.dc[x].w == 0 && int'(c.dc[x].d) <= cur_dmax) w0++;
      check_count++;
      if (sb.n_checked != w0)
        tb_error($sformatf("%m: %s: %0d DC values compared, the model has %0d for levels 0..%0d of window 0",
                           c.name, sb.n_checked, w0, cur_dmax));
    end
    sb = null;
    n_tasks++;
    repeat ($urandom_range(0, 3)) @(posedge clk);
  endtask

  task automatic run_set(string dir);
    string      names[$];
    genasm_case c;
    read_case_names(dir, names);
    `CHECK_TRUE(names.size() >= 14);
    foreach (names[x]) begin
      c = new();
      if (!c.load(dir, names[x])) continue;
      run_case(c);
    end
  endtask

  initial begin
    repeat (3) @(posedge clk);
    rst_n = 1'b1;
    repeat (2) @(posedge clk);
    run_set("vectors_window");
    run_set("vectors_filter");
    $display("%m: NUM_PE = %0d: %0d tasks, %0d passes, %0d (i, d) values compared", NUM_PE, n_tasks, n_passes,
             n_values);
    `CHECK_TRUE(n_tasks >= 100 && n_values > 60000);
    if (NUM_PE < 64) `CHECK_TRUE(n_passes > n_tasks + 5);
    done = 1;
  end

endmodule

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  bit [1:0] done;

  array_bench #(.NUM_PE(64)) u_pe64 (.done(done[0]));
  array_bench #(.NUM_PE(8))  u_pe8  (.done(done[1]));

  initial tb_watchdog(5ms);

  initial begin
    wait (&done);
    tb_finish();
  end

endmodule
