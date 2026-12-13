// verif/chip/m1_dc_regress/tb_m1_dc_regress.sv -- M1 chip test: the random regression
// (task L1-4). Every result is compared with the C model's, bit for bit: the edit distance or
// "no match" of genasm_filter_dump for FILTER tasks and of genasm_dump's window 0 for WINDOW
// tasks (D-012).
//
// The tasks are sent back to back, FILTER and WINDOW mixed, without waiting for results, so
// both task slots are in use and the input stream is stalled by the chip when they are full
// (always in bypass mode, where the core is slower than the stream). Each mode runs the whole
// set twice: once with the host always ready, once with random stalls on both streams
// (idle cycles between input bytes, so_ready low at random). The unused bits of the last
// pattern and text byte are random: the chip must ignore them.
//
// At the end TASKS_IN and TASKS_OUT equal the number of tasks, SYNC_DROPS and REJECTS are 0 and
// STATUS is idle.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  genasm_chip_harness h ();

  genasm_case cases[$];

  task automatic load_set(input string dir);
    string      names[$];
    genasm_case c;
    read_case_names(dir, names);
    foreach (names[x]) begin
      c = new();
      if (c.load(dir, names[x])) cases.push_back(c);
    end
  endtask

  // All cases in a random order, back to back.
  task automatic run_all(input int unsigned si_stall, input int unsigned so_stall);
    int unsigned order[];
    logic [31:0] cycles;

    order = new[cases.size()];
    foreach (order[x]) order[x] = x;
    order.shuffle();
    h.si_stall_pct = si_stall;
    h.so_stall_pct = so_stall;
    foreach (order[x]) h.run_case(cases[order[x]], 8'($urandom()));
    h.wait_results();
    h.si_stall_pct = 0;
    h.so_stall_pct = 0;
  endtask

  task automatic run_mode(input bit bypass);
    int unsigned results_before;
    realtime     t0;
    $display("---- %s mode", bypass ? "bypass" : "PLL");
    h.power_up(bypass);
    results_before = h.n_results;

    t0 = $realtime;
    run_all(0, 0);
    $display("%0d tasks back to back in %0.1f us (%0.0f ns per task)", cases.size(), ($realtime - t0) / 1000.0,
             ($realtime - t0) / cases.size());
    run_all(30, 30);

    `CHECK_EQ(h.n_results - results_before, 2 * cases.size());
    h.spi_expect(h.A_TASKS_IN, 2 * cases.size(), "(TASKS_IN)");
    h.spi_expect(h.A_TASKS_OUT, 2 * cases.size(), "(TASKS_OUT)");
    h.spi_expect(h.A_SYNC_DROPS, 32'h0, "(SYNC_DROPS)");
    h.spi_expect(h.A_REJECTS, 32'h0, "(REJECTS)");
    h.spi_expect(h.A_STATUS, h.idle_status(), "(STATUS after the regression)");
  endtask

  initial tb_watchdog(200ms);

  initial begin
    load_set("vectors_filter");
    load_set("vectors_window");
    $display("%0d cases", cases.size());
`ifdef GLS
    `CHECK_TRUE(cases.size() >= 50);     // flow/gls/run.sh builds a small set for the netlist
`else
    `CHECK_TRUE(cases.size() >= 800);
`endif

    run_mode(1);
    run_mode(0);

    $display("%0d result records: %0d hits, %0d misses", h.n_results, h.n_hits, h.n_misses);
`ifdef GLS
    `CHECK_TRUE(h.n_hits > 150 && h.n_misses > 10);
`else
    `CHECK_TRUE(h.n_hits > 2000 && h.n_misses > 200);
`endif
    tb_finish();
  end

endmodule
