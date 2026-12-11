// verif/common/genasm_dc_sb_pkg.sv -- GenASM-DC scoreboard for the M1 testbenches.
//
// The golden model (docs/spec/dump_format.md) gives one DC record per window w, text iteration
// i and error level d. The RTL computes the same values in its own order and on its own cycles
// (a systolic array produces level d of iteration i one cycle after level d-1), so the
// scoreboard is keyed by (w, i, d) and never by time:
//
//   genasm_case   c  = new();  void'(c.load(vectors_dir(), "p000012"));
//   dc_scoreboard sb = new(c);
//   ...
//   // whenever the DUT finishes an error level (a monitor on the PE outputs):
//   sb.check_dc(w, i, d, r, m, ins, del);
//   // when the DUT reports a window's result / the task's result:
//   sb.check_hit(w, found, ed);
//   sb.check_result(found, ed);
//   ...
//   sb.report();   // every record was seen exactly once
//
// A value that differs, a key the model does not have, and a key reported twice are errors
// (counted in genasm_tb_pkg). report() adds an error for every record the DUT never produced.
// The M1 array computes levels 0 .. min(k, m-1) only (the level-m rule, spec 8.1), fewer than
// the model's 0 .. k: set level_limit to that number and the records above it are not expected
// (and are an error if the DUT reports one).
//
// What is compared: R and the three bitvectors the hardware stores per PE (M, I, D). The model
// also has S; the hardware recovers it as D << 1, which holds for every record with d > 0
// (checked once per case here, so a testbench does not need to).
// The dump has full 64-bit words. Bits at and above the window's pattern length m_w are not
// used by the hit test or by traceback; set compare_all_bits = 0 to compare only bits
// [m_w-1:0] if the RTL and the team agree that the upper bits are don't-care.
//
// dc_pe() is the reference for one PE: one error level of one text iteration.

`include "genasm_tb_macros.svh"

package genasm_dc_sb_pkg;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  typedef struct packed {
    logic [63:0] r, m, s, del, ins;
  } pe_out_t;

  // One GenASM-DC step (dump_format.md 3.1). `first` selects error level 0.
  //   pm         pattern bitmask of this iteration's text character
  //   old_r      R[d] of the previous iteration (the initial value before the first)
  //   old_r_dm1  R[d-1] of the previous iteration
  //   r_dm1      R[d-1] of this iteration
  function automatic pe_out_t dc_pe(input bit first, input logic [63:0] pm, input logic [63:0] old_r,
                                    input logic [63:0] old_r_dm1, input logic [63:0] r_dm1);
    pe_out_t o;
    o.m = (old_r << 1) | pm;
    if (first) begin
      o.s   = '1;
      o.del = '1;
      o.ins = '1;
    end else begin
      o.del = old_r_dm1;
      o.s   = old_r_dm1 << 1;
      o.ins = r_dm1 << 1;
    end
    o.r = o.m & o.s & o.del & o.ins;
    return o;
  endfunction

  // Initial R[d] of a window: all ones in the aligner, all ones << d in the filter.
  function automatic logic [63:0] dc_init(input bit is_filter, input int unsigned d);
    if (!is_filter) return '1;
    return (d >= 64) ? 64'h0 : (64'hFFFF_FFFF_FFFF_FFFF << d);
  endfunction

  class dc_scoreboard;
    genasm_case  c;
    bit          compare_all_bits = 1;
    int          level_limit = -1;  // >= 0: the DUT computes error levels 0 .. level_limit only
    int unsigned n_checked = 0;   // DC records compared
    int unsigned n_hits    = 0;   // window results compared

    local int unsigned base[];    // index in c.dc of each window's first record
    local bit          seen[];    // per DC record
    local bit          hit_seen[];

    function new(genasm_case c);
      int unsigned idx = 0;
      this.c = c;
      base     = new[c.n_win];
      hit_seen = new[c.n_win];
      foreach (c.win[w]) begin
        base[w] = idx;
        idx += c.win[w].n * (c.win[w].k + 1);
        // A window without a match ends the case: later windows do not exist.
      end
      seen = new[c.n_dc];
      if (idx != c.n_dc)
        tb_error($sformatf("%s: the windows account for %0d DC records, dc.hex has %0d", c.name, idx, c.n_dc));
      foreach (c.dc[x]) begin
        if (c.dc[x].d != 0 && c.dc[x].s !== (c.dc[x].del << 1))
          tb_error($sformatf("%s: record %0d: S is not D << 1", c.name, x));
      end
    endfunction

    // Index in c.dc of record (w, i, d), or -1 if the model has no such record.
    function int index(int w, int i, int d);
      int unsigned x;
      if (w < 0 || w >= int'(c.n_win)) return -1;
      if (i < 0 || i >= int'(c.win[w].n) || d < 0 || d > int'(c.win[w].k)) return -1;
      // Records are in computation order: i descending, d ascending.
      x = base[w] + (c.win[w].n - 1 - i) * (c.win[w].k + 1) + d;
      if (x >= c.n_dc) return -1;
      return int'(x);
    endfunction

    local function logic [63:0] used_bits(int w);
      if (compare_all_bits || c.win[w].m >= 64) return '1;
      return (64'h1 << c.win[w].m) - 64'h1;
    endfunction

    local function bit claim(int w, int i, int d, output int x);
      x = index(w, i, d);
      if (x >= 0 && level_limit >= 0 && d > level_limit) begin
        tb_error($sformatf("%s: DC value for (w=%0d, i=%0d, d=%0d), above the level limit %0d", c.name, w, i, d,
                           level_limit));
        return 0;
      end
      if (x < 0) begin
        tb_error($sformatf("%s: DC value for (w=%0d, i=%0d, d=%0d), which the model does not have", c.name, w, i, d));
        return 0;
      end
      if (seen[x]) begin
        tb_error($sformatf("%s: DC value for (w=%0d, i=%0d, d=%0d) reported twice", c.name, w, i, d));
        return 0;
      end
      seen[x] = 1;
      n_checked++;
      return 1;
    endfunction

    local function void compare(string what, int w, int i, int d, logic [63:0] got, logic [63:0] want);
      logic [63:0] mask = used_bits(w);
      check_count++;
      if ((got & mask) !== (want & mask))
        tb_error($sformatf("%s: %s of (w=%0d, i=%0d, d=%0d): got %h, expected %h", c.name, what, w, i, d,
                           got & mask, want & mask));
    endfunction

    // R and the stored bitvectors of one error level.
    function void check_dc(int w, int i, int d, logic [63:0] r, logic [63:0] m, logic [63:0] ins,
                           logic [63:0] del);
      int x;
      if (!claim(w, i, d, x)) return;
      compare("R", w, i, d, r, c.dc[x].r);
      compare("M", w, i, d, m, c.dc[x].m);
      compare("I", w, i, d, ins, c.dc[x].ins);
      compare("D", w, i, d, del, c.dc[x].del);
    endfunction

    // R and oldR, the two registers of an M1 PE (dc_pe: r_q and old_q).
    function void check_r_old(int w, int i, int d, logic [63:0] r, logic [63:0] old_r);
      int x;
      if (!claim(w, i, d, x)) return;
      compare("R", w, i, d, r, c.dc[x].r);
      compare("oldR", w, i, d, old_r, c.dc[x].old_r);
    endfunction

    // R only, for a DUT stage that does not expose the stored bitvectors.
    function void check_r(int w, int i, int d, logic [63:0] r);
      int x;
      if (!claim(w, i, d, x)) return;
      compare("R", w, i, d, r, c.dc[x].r);
    endfunction

    // Result of one window: found = a match within k_w, ed = its error level.
    function void check_hit(int w, logic found, int unsigned ed);
      if (w < 0 || w >= int'(c.n_win)) begin
        tb_error($sformatf("%s: result for window %0d, which the model does not have", c.name, w));
        return;
      end
      if (hit_seen[w]) tb_error($sformatf("%s: result for window %0d reported twice", c.name, w));
      hit_seen[w] = 1;
      n_hits++;
      check_count++;
      if (c.win[w].hit_ed === NONE32) begin
        if (found !== 1'b0)
          tb_error($sformatf("%s: window %0d: a match with %0d errors, the model has none", c.name, w, ed));
      end else if (found !== 1'b1 || ed != c.win[w].hit_ed) begin
        tb_error($sformatf("%s: window %0d: found=%b ed=%0d, expected a match with %0d errors", c.name, w, found,
                           ed, c.win[w].hit_ed));
      end
    endfunction

    // Result of the whole task (the filter chip's output): found and the edit distance.
    function void check_result(logic found, int unsigned ed);
      check_count++;
      if (c.status != 0) begin
        if (found !== 1'b0)
          tb_error($sformatf("%s: result: a match with %0d errors, the model has none", c.name, ed));
      end else if (found !== 1'b1 || ed != c.ed) begin
        tb_error($sformatf("%s: result: found=%b ed=%0d, expected a match with %0d errors", c.name, found, ed, c.ed));
      end
    endfunction

    // A record the DUT is expected to produce: every one, or those up to level_limit.
    local function bit wanted(int unsigned x);
      return level_limit < 0 || int'(c.dc[x].d) <= level_limit;
    endfunction

    // Number of DC records the DUT has not produced.
    function int unsigned missing();
      int unsigned n = 0;
      foreach (seen[x]) if (!seen[x] && wanted(x)) n++;
      return n;
    endfunction

    // End of the case: every DC record and every window result was seen.
    function void report();
      int unsigned n = missing();
      check_count++;
      if (n != 0) begin
        foreach (seen[x]) begin
          if (!seen[x] && wanted(x)) begin
            tb_error($sformatf("%s: %0d of %0d DC records never produced, first (w=%0d, i=%0d, d=%0d)", c.name, n,
                               c.n_dc, c.dc[x].w, c.dc[x].i, c.dc[x].d));
            break;
          end
        end
      end
      foreach (hit_seen[w])
        if (!hit_seen[w]) tb_error($sformatf("%s: no result for window %0d", c.name, w));
    endfunction
  endclass

endpackage
