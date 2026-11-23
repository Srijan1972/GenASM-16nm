// verif/unit/tb_pkg_selftest/tb_pkg_selftest.sv -- checks the testbench package itself.
//
// There is no DUT. The test loads golden-model vectors (prep.sh: C model -> dump -> dump2hex)
// through genasm_tb_pkg and recomputes them in SystemVerilog:
//   * the pattern bitmasks, from pattern.hex;
//   * every DC record (R, oldR, M, S, D, I), from text.hex and the equations of
//     docs/spec/dump_format.md section 3.1;
//   * the hit of every window and every traceback step (section 3.2).
// So it proves the whole vector path and the readers, and the functions below are a
// behavioral reference that the M1/M2 scoreboards can start from.
// It also checks that `CHECK_EQ really reports a mismatch.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  localparam int K_MAX = 64;

  // Bit j is 0 iff pattern character m-1-j of the window equals `base`.
  function automatic logic [63:0] bitmask(genasm_case c, win_rec_t w, logic [1:0] base);
    logic [63:0] mask = '1;
    for (int unsigned p = 0; p < w.m; p++)
      if (c.pattern[w.pat_start + p] == base) mask[w.m - 1 - p] = 1'b0;
    return mask;
  endfunction

  // Replays one case. `prev_op` is the last traceback op of the alignment so far.
  task automatic check_case(genasm_case c);
    int unsigned dc_idx = 0;
    int unsigned tb_idx = 0;
    logic [3:0]  prev_op = 4'hF; // none yet

    `CHECK_EQ(c.win.size(), c.n_win);
    `CHECK_EQ(c.dc.size(), c.n_dc);
    `CHECK_EQ(c.tb.size(), c.n_tb);

    foreach (c.win[wi]) begin
      win_rec_t    w = c.win[wi];
      logic [63:0] pm[4];
      logic [63:0] r[K_MAX+1], old_r[K_MAX+1];
      logic [63:0] m_bv, s_bv, d_bv, i_bv;
      int unsigned first_dc = dc_idx;
      logic [31:0] hit = NONE32;

      `CHECK_TRUE(w.k <= K_MAX);
      `CHECK_TRUE(w.m >= 1 && w.m <= 64);

      for (int b = 0; b < 4; b++) pm[b] = bitmask(c, w, 2'(b));
      `CHECK_EQ(c.pm[wi].a, pm[0]);
      `CHECK_EQ(c.pm[wi].c, pm[1]);
      `CHECK_EQ(c.pm[wi].g, pm[2]);
      `CHECK_EQ(c.pm[wi].t, pm[3]);

      // ------------------------------------------------------------ GenASM-DC
      for (int unsigned d = 0; d <= w.k; d++) r[d] = c.is_filter ? ('1 << d) : '1;

      for (int i = int'(w.n) - 1; i >= 0; i--) begin
        logic [63:0] cur = pm[c.text[w.text_start + i]];
        old_r = r;
        for (int unsigned d = 0; d <= w.k; d++) begin
          dc_rec_t rec;
          if (d == 0) begin
            m_bv = (old_r[0] << 1) | cur;
            s_bv = '1;
            d_bv = '1;
            i_bv = '1;
          end else begin
            d_bv = old_r[d-1];
            s_bv = old_r[d-1] << 1;
            i_bv = r[d-1] << 1;
            m_bv = (old_r[d] << 1) | cur;
          end
          r[d] = m_bv & s_bv & d_bv & i_bv;

          if (dc_idx >= c.n_dc) begin
            tb_error($sformatf("%s: window %0d needs more DC records than the %0d in dc.hex", c.name, wi, c.n_dc));
            return;
          end
          rec = c.dc[dc_idx++];
          `CHECK_EQ(rec.w, wi);
          `CHECK_EQ(rec.i, i);
          `CHECK_EQ(rec.d, d);
          `CHECK_EQ(rec.r, r[d]);
          `CHECK_EQ(rec.old_r, old_r[d]);
          `CHECK_EQ(rec.m, m_bv);
          `CHECK_EQ(rec.s, s_bv);
          `CHECK_EQ(rec.del, d_bv);
          `CHECK_EQ(rec.ins, i_bv);
        end
      end

      for (int unsigned d = 0; d <= w.k; d++)
        if (hit == NONE32 && r[d][w.m-1] == 1'b0) hit = d;
      `CHECK_EQ(w.hit_ed, hit);
      if (hit == NONE32) begin
        `CHECK_EQ(c.status, 1);
        break;
      end
      if (c.is_filter) begin
        `CHECK_EQ(c.ed, hit);
        break;
      end

      // ------------------------------------------------------------ GenASM-TB
      begin
        int          pattern_i = int'(w.m) - 1;
        int unsigned text_i = 0;
        int          cur_error = int'(hit);
        int unsigned text_used = 0, pat_used = 0, step = 0;
        int unsigned limit = c.w_size - c.overlap;

        while (text_used < limit && pat_used < limit && pattern_i >= 0 && cur_error >= 0) begin
          // DC record (text_i, cur_error) of this window: i runs downwards in dc.hex.
          dc_rec_t    e = c.dc[first_dc + (w.n - 1 - text_i) * (w.k + 1) + cur_error];
          logic [3:0] op;
          tb_rec_t    rec;

          `CHECK_EQ(e.i, text_i);
          `CHECK_EQ(e.d, cur_error);
          if (prev_op == OP_I && !e.ins[pattern_i])      op = OP_I;
          else if (prev_op == OP_D && !e.del[pattern_i]) op = OP_D;
          else if (!e.m[pattern_i])                      op = OP_M;
          else if (!e.s[pattern_i])                      op = OP_S;
          else if (!e.del[pattern_i])                    op = OP_D;
          else if (!e.ins[pattern_i])                    op = OP_I;
          else begin
            tb_error($sformatf("%s: window %0d traceback has no edge to follow", c.name, wi));
            return;
          end

          if (tb_idx >= c.n_tb) begin
            tb_error($sformatf("%s: traceback needs more steps than the %0d in tb.hex", c.name, c.n_tb));
            return;
          end
          rec = c.tb[tb_idx++];
          `CHECK_EQ(rec.w, wi);
          `CHECK_EQ(rec.step, step);
          `CHECK_EQ(rec.pattern_i, pattern_i);
          `CHECK_EQ(rec.text_i, text_i);
          `CHECK_EQ(rec.cur_error, cur_error);
          `CHECK_EQ(rec.op, op);

          if (op != OP_I) begin
            text_i++;
            text_used++;
          end
          if (op != OP_D) begin
            pattern_i--;
            pat_used++;
          end
          if (op != OP_M) cur_error--;
          prev_op = op;
          step++;
        end
        `CHECK_EQ(w.text_consumed, text_used);
        `CHECK_EQ(w.pat_consumed, pat_used);
      end
    end

    `CHECK_EQ(dc_idx, c.n_dc);
    `CHECK_EQ(tb_idx, c.n_tb);
  endtask

  initial tb_watchdog(1ms);

  initial begin
    string       names[$];
    string       dir;
    genasm_case  c;
    int unsigned errors_before;

    dir = vectors_dir();

    // A mismatch must be counted, including an X in the value under test.
    errors_before = error_count;
    mute_errors = 1; // keep these two expected errors out of the log
    `CHECK_EQ(8'h5a, 8'ha5);
    `CHECK_EQ(4'b10x1, 4'b1001);
    if (error_count != errors_before + 2) begin
      $display("ERROR: CHECK_EQ did not report two deliberate mismatches");
      $display("TEST FAILED");
      $finish;
    end
    error_count = errors_before;
    mute_errors = 0;

    read_case_names(dir, names);
    `CHECK_TRUE(names.size() >= 10);
    foreach (names[x]) begin
      c = new();
      if (c.load(dir, names[x])) begin
        $display("case %-12s n=%0d m=%0d k=%0d windows=%0d dc=%0d tb=%0d %s", c.name, c.n, c.m, c.k,
                 c.n_win, c.n_dc, c.n_tb, c.is_filter ? "filter" : "aligner");
        check_case(c);
      end
    end
    tb_finish();
  end
endmodule
