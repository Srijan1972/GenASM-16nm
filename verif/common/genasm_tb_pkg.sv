// verif/common/genasm_tb_pkg.sv -- shared testbench code: checks with an error count, the
// end-of-test verdict, a timeout watchdog, and readers for the golden-model vectors that
// model/tools/dump2hex.py writes (docs/spec/dump_format.md, section 5).
//
// Use together with verif/common/genasm_tb_macros.svh. A testbench looks like:
//
//   module tb;
//     import genasm_tb_pkg::*;
//     `TB_WAVES
//     initial tb_watchdog(1ms);
//     initial begin
//       ...
//       `CHECK_EQ(dut_q, expected_q);
//       ...
//       tb_finish();
//     end
//   endmodule

package genasm_tb_pkg;
  timeunit 1ns;
  timeprecision 1ps;

  // ---------------------------------------------------------------- checks and verdict

  int unsigned check_count = 0;
  int unsigned error_count = 0;
  int unsigned max_errors_printed = 20; // further mismatches are only counted
  bit          mute_errors = 0;         // count errors without printing (for tests of the checks)

  function automatic void tb_error(string msg);
    error_count++;
    if (mute_errors) return;
    if (error_count <= max_errors_printed) $display("ERROR @%0.3f ns: %s", $realtime, msg);
    else if (error_count == max_errors_printed + 1) $display("ERROR: more errors follow, not printed");
  endfunction

  // Use through `CHECK_EQ. Values are compared with !==, so X and Z never compare equal to 0/1.
  function automatic void check_eq(string what, logic [511:0] got, logic [511:0] expected);
    check_count++;
    if (got !== expected) tb_error($sformatf("%s: got %0h, expected %0h", what, got, expected));
  endfunction

  // Use through `CHECK_TRUE.
  function automatic void check_true(string what, logic condition);
    check_count++;
    if (condition !== 1'b1) tb_error($sformatf("%s: not true", what));
  endfunction

  // Prints the verdict and ends the simulation. verif/run_sim.sh passes a test only if the
  // log has the line "TEST PASSED" and no "TEST FAILED". A test that checked nothing fails.
  task automatic tb_finish();
    $display("%0d checks, %0d errors", check_count, error_count);
    if (check_count == 0) begin
      $display("ERROR: the test made no checks");
      $display("TEST FAILED");
    end else if (error_count != 0) begin
      $display("TEST FAILED");
    end else begin
      $display("TEST PASSED");
    end
    $finish;
  endtask

  // Start once from an initial block: fails the test if it is still running after `limit`.
  task automatic tb_watchdog(time limit);
    #limit;
    tb_error($sformatf("watchdog: test still running after %0d ns", limit));
    tb_finish();
  endtask

  // ---------------------------------------------------------------- golden-model vectors

  // Directory with index.txt and one directory per case. Override with +VECTORS=<dir>.
  function automatic string vectors_dir();
    string dir;
    if (!$value$plusargs("VECTORS=%s", dir)) dir = "vectors";
    return dir;
  endfunction

  // Case names listed in <dir>/index.txt, in file order.
  function automatic void read_case_names(string dir, ref string names[$]);
    int    fd;
    string name;
    names.delete();
    fd = $fopen({dir, "/index.txt"}, "r");
    if (fd == 0) begin
      tb_error({"cannot open ", dir, "/index.txt"});
      return;
    end
    while ($fscanf(fd, "%s", name) == 1) names.push_back(name);
    $fclose(fd);
  endfunction

  localparam logic [31:0] NONE32 = 32'hFFFF_FFFF; // "no value" in a 32-bit vector field

  // Op codes in tb.hex; the order of upstream's traceback matrix.
  typedef enum logic [3:0] {OP_M = 4'd0, OP_S = 4'd1, OP_D = 4'd2, OP_I = 4'd3} tb_op_t;

  typedef struct packed {
    logic [31:0] text_start, pat_start, n, m, k, hit_ed, text_consumed, pat_consumed;
  } win_rec_t; // one line of win.hex

  typedef struct packed {
    logic [63:0] a, c, g, t;
  } pm_rec_t; // one line of pm.hex

  typedef struct packed {
    logic [15:0] w, i, d, rsvd;
    logic [63:0] r, old_r, m, s, del, ins;
  } dc_rec_t; // one line of dc.hex

  typedef struct packed {
    logic [15:0] w, step, pattern_i, text_i, cur_error;
    logic [11:0] rsvd;
    logic [3:0]  op;
  } tb_rec_t; // one line of tb.hex

  // One golden-model case, as written by dump2hex.py.
  class genasm_case;
    string       name;
    int unsigned n, m, k, w_size, overlap; // text length, pattern length, k, W, O
    int unsigned n_win, n_dc, n_tb;
    logic [31:0] status;                   // 0 ok, 1 no_alignment
    logic [31:0] ed;                       // NONE32 unless status is ok
    bit          is_filter;                // written by genasm_filter_dump

    logic [1:0]  text[];                   // A=0 C=1 G=2 T=3
    logic [1:0]  pattern[];
    win_rec_t    win[];
    pm_rec_t     pm[];
    dc_rec_t     dc[];                     // in computation order: i descending, d ascending
    tb_rec_t     tb[];

    // Loads <dir>/<name>/*.hex. Returns 0 (and counts an error) if case.hex cannot be read.
    function bit load(string dir, string case_name);
      logic [31:0]  header[11];
      logic [255:0] raw256[];
      logic [447:0] raw_dc[];
      logic [95:0]  raw_tb[];
      string        base;

      name = case_name;
      base = {dir, "/", case_name, "/"};
      foreach (header[x]) header[x] = 'x;
      $readmemh({base, "case.hex"}, header);
      if ($isunknown(header[10])) begin
        tb_error({"cannot read ", base, "case.hex"});
        return 0;
      end
      n         = header[0];
      m         = header[1];
      k         = header[2];
      w_size    = header[3];
      overlap   = header[4];
      n_win     = header[5];
      n_dc      = header[6];
      n_tb      = header[7];
      status    = header[8];
      ed        = header[9];
      is_filter = header[10][0];

      text = new[n];
      pattern = new[m];
      $readmemh({base, "text.hex"}, text);
      $readmemh({base, "pattern.hex"}, pattern);

      win = new[n_win];
      pm = new[n_win];
      if (n_win != 0) begin
        raw256 = new[n_win];
        $readmemh({base, "win.hex"}, raw256);
        foreach (win[x]) win[x] = win_rec_t'(raw256[x]);
        $readmemh({base, "pm.hex"}, raw256);
        foreach (pm[x]) pm[x] = pm_rec_t'(raw256[x]);
      end

      dc = new[n_dc];
      if (n_dc != 0) begin
        raw_dc = new[n_dc];
        $readmemh({base, "dc.hex"}, raw_dc);
        foreach (dc[x]) dc[x] = dc_rec_t'(raw_dc[x]);
      end

      tb = new[n_tb];
      if (n_tb != 0) begin
        raw_tb = new[n_tb];
        $readmemh({base, "tb.hex"}, raw_tb);
        foreach (tb[x]) tb[x] = tb_rec_t'(raw_tb[x]);
      end
      return 1;
    endfunction
  endclass

endpackage
