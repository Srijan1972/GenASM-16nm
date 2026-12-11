// verif/unit/dc_scoreboard/tb_dc_scoreboard.sv -- self-test of the M1 DC scoreboard
// (verif/common/genasm_dc_sb_pkg.sv). No RTL: the "DUT" is a reference model of the linear
// cyclic systolic array, written here from the algorithm (dump_format.md 3.1) and the array
// structure in the spec (PE x handles error levels d = x mod NUM_PE).
//
// Why a systolic model and not a replay of the dump: the array produces its values in a
// different order from the C code. The C code finishes all error levels of one text character
// before the next character; the array computes level d of character number `it` in cycle
// it + d, so many characters are in flight at once. The scoreboard must not care, and this
// test shows that it does not.
//
// The model, per window of n characters and error levels 0..k:
//   * cycle t: PE p works on the level d = p (mod NUM_PE) for which 0 <= t - d < n, on
//     character number it = t - d (text index i = n - 1 - it);
//   * it keeps R[d] for its own next cycle and passes R[d] and the oldR[d] it used to PE p+1,
//     which needs them one cycle later as R[d-1] and oldR[d-1];
//   * with k >= NUM_PE the levels wrap: PE 0 computes level NUM_PE from PE NUM_PE-1's
//     outputs. A PE can only hold one level at a time, which is the case as long as
//     n <= NUM_PE; the model reports an error if two levels meet in one PE.
//   The hit is the lowest level whose final R has bit m-1 clear.
//
// Covered: W = 64 on 64 PEs (the chip), including k >= 64, which uses the wrap; W = 8 on 8 PEs
// with nine levels (wrap on a small array); the filter's initial values; windows with no
// match. Then the scoreboard's own checks: a wrong bit, a missing value, a repeated value, a
// value the model does not have and a wrong window result must each be reported.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;
  import genasm_dc_sb_pkg::*;

  `TB_WAVES

  // What to break in the model's output, for the scoreboard's own checks.
  typedef enum {INJ_NONE, INJ_FLIP_R, INJ_FLIP_M, INJ_SKIP, INJ_REPEAT, INJ_BAD_KEY, INJ_BAD_HIT} inject_t;

  int unsigned n_wrap_levels = 0;  // error levels computed through the wrap link
  int unsigned n_events      = 0;
  int unsigned max_in_flight = 0;  // most PEs busy in one cycle

  // One window on a cyclic array of num_pe PEs. Reports every value to the scoreboard in
  // the order the array produces it. `inject` breaks the event numbered `inject_at`.
  task automatic run_window(genasm_case c, dc_scoreboard sb, int wi, int num_pe, bit r_only,
                            inject_t inject, int unsigned inject_at, ref int unsigned event_no);
    win_rec_t    w = c.win[wi];
    int          n = int'(w.n);
    int          k = int'(w.k);
    logic [63:0] pm[4];
    logic [63:0] reg_r[], reg_old[];   // per PE: the R it computed last cycle, the oldR it used
    logic [63:0] nxt_r[], nxt_old[];
    logic [63:0] final_r[];
    bit          found = 0;
    int unsigned ed = 0;

    pm[0] = c.pm[wi].a;
    pm[1] = c.pm[wi].c;
    pm[2] = c.pm[wi].g;
    pm[3] = c.pm[wi].t;
    reg_r   = new[num_pe];
    reg_old = new[num_pe];
    final_r = new[k + 1];
    foreach (reg_r[p]) begin
      reg_r[p]   = 'x;
      reg_old[p] = 'x;
    end

    for (int t = 0; t <= n - 1 + k; t++) begin
      int unsigned busy = 0;
      nxt_r   = reg_r;
      nxt_old = reg_old;
      for (int p = 0; p < num_pe; p++) begin
        int          level = -1;
        int          it, i, q;
        logic [63:0] old_r;
        pe_out_t     o;

        for (int d = p; d <= k; d += num_pe) begin
          if (t - d >= 0 && t - d < n) begin
            if (level != -1)
              tb_error($sformatf("%s window %0d: PE %0d has levels %0d and %0d in cycle %0d", c.name, wi, p, level, d, t));
            level = d;
          end
        end
        if (level < 0) continue;
        busy++;

        it    = t - level;
        i     = n - 1 - it;
        old_r = (it == 0) ? dc_init(c.is_filter, level) : reg_r[p];
        if (level == 0) begin
          o = dc_pe(1'b1, pm[c.text[w.text_start + i]], old_r, 'x, 'x);
        end else begin
          q = (p + num_pe - 1) % num_pe;   // the PE that computed level - 1 one cycle ago
          o = dc_pe(1'b0, pm[c.text[w.text_start + i]], old_r, reg_old[q], reg_r[q]);
          if (level >= num_pe && it == 0) n_wrap_levels++;
        end
        nxt_r[p]   = o.r;
        nxt_old[p] = old_r;
        if (it == n - 1) final_r[level] = o.r;

        // ---- report to the scoreboard, as a monitor on the PE outputs would
        begin
          logic [63:0] r = o.r, m = o.m;
          bit          send = 1;
          if (inject != INJ_NONE && event_no == inject_at) begin
            case (inject)
              INJ_FLIP_R:  r[0] = ~r[0];
              INJ_FLIP_M:  m[0] = ~m[0];
              INJ_SKIP:    send = 0;
              INJ_REPEAT:  sb.check_dc(wi, i, level, r, m, o.ins, o.del);
              INJ_BAD_KEY: sb.check_dc(wi, n, level, r, m, o.ins, o.del);
              default: ;
            endcase
          end
          if (send) begin
            if (r_only) sb.check_r(wi, i, level, r);
            else        sb.check_dc(wi, i, level, r, m, o.ins, o.del);
          end
          event_no++;
          n_events++;
        end
      end
      if (busy > max_in_flight) max_in_flight = busy;
      reg_r   = nxt_r;
      reg_old = nxt_old;
    end

    for (int d = 0; d <= k; d++) begin
      if (!found && final_r[d][w.m - 1] === 1'b0) begin
        found = 1;
        ed    = d;
      end
    end
    if (inject == INJ_BAD_HIT) found = ~found;
    sb.check_hit(wi, found, ed);
    // The filter is one window: its hit is the task's result.
    if (c.is_filter) sb.check_result(found, ed);
  endtask

  // Every window of one case. Returns the number of events (values reported).
  task automatic run_case(genasm_case c, int num_pe, bit r_only, bit low_bits_only, inject_t inject,
                          int unsigned inject_at, output int unsigned events);
    dc_scoreboard sb = new(c);
    sb.compare_all_bits = !low_bits_only;
    events = 0;
    foreach (c.win[wi]) run_window(c, sb, wi, num_pe, r_only, inject, inject_at, events);
    sb.report();
  endtask

  // All cases of one vector directory, clean. Returns how many ran.
  task automatic run_set(string dir, int num_pe, output int unsigned cases);
    string       names[$];
    genasm_case  c;
    int unsigned events;

    cases = 0;
    read_case_names(dir, names);
    foreach (names[x]) begin
      c = new();
      if (!c.load(dir, names[x])) continue;
      if (c.m > 64 && c.is_filter) continue;   // multi-word filter bitvectors: not a chip case
      run_case(c, num_pe, 1'b0, 1'b0, INJ_NONE, 0, events);
      run_case(c, num_pe, 1'b1, 1'b1, INJ_NONE, 0, events);   // R only, low bits only
      $display("%-14s %-8s n=%0d m=%0d k=%0d windows=%0d: %0d values on %0d PEs", c.name,
               c.is_filter ? "filter" : "aligner", c.n, c.m, c.k, c.n_win, events, num_pe);
      cases++;
    end
  endtask

  // The scoreboard must report `inject` on case `name` of `dir`.
  task automatic must_catch(string dir, string name, int num_pe, inject_t inject);
    genasm_case  c = new();
    int unsigned events, errors_before;

    if (!c.load(dir, name)) return;
    errors_before = error_count;
    mute_errors   = 1;   // these errors are the expected outcome
    run_case(c, num_pe, 1'b0, 1'b0, inject, c.n_dc / 2, events);
    mute_errors   = 0;
    if (error_count == errors_before) begin
      error_count = errors_before;
      tb_error($sformatf("the scoreboard did not report %s on %s", inject.name(), name));
    end else begin
      error_count = errors_before;
      check_count++;
    end
  endtask

  initial tb_watchdog(1ms);

  initial begin
    int unsigned cases, wrap_before;

    run_set("vectors_w64", 64, cases);
    `CHECK_TRUE(cases >= 14);
    `CHECK_TRUE(n_wrap_levels >= 2);          // k >= 64: level 64 came through the wrap link
    `CHECK_TRUE(max_in_flight == 64);         // every PE busy at once

    wrap_before = n_wrap_levels;
    run_set("vectors_w8", 8, cases);
    `CHECK_TRUE(cases >= 12);
    `CHECK_TRUE(n_wrap_levels > wrap_before + 12);

    run_set("vectors_filter", 64, cases);
    `CHECK_TRUE(cases >= 10);

    // The scoreboard's own checks.
    must_catch("vectors_w64", "r000003", 64, INJ_FLIP_R);
    must_catch("vectors_w64", "r000003", 64, INJ_FLIP_M);
    must_catch("vectors_w64", "r000003", 64, INJ_SKIP);
    must_catch("vectors_w64", "r000003", 64, INJ_REPEAT);
    must_catch("vectors_w64", "r000003", 64, INJ_BAD_KEY);
    must_catch("vectors_w64", "r000003", 64, INJ_BAD_HIT);
    must_catch("vectors_w64", "miss", 64, INJ_BAD_HIT);
    must_catch("vectors_filter", "filter_fig3", 64, INJ_BAD_HIT);

    $display("%0d values reported, %0d error levels through the wrap link, up to %0d PEs busy in a cycle",
             n_events, n_wrap_levels, max_in_flight);
    tb_finish();
  end

endmodule
