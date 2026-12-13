// verif/chip/m1_pll/tb_m1_pll.sv -- M1 chip test: a regression subset at speed (task L1-4).
// PLL mode only: the core runs at 1 GHz, the input stream at 100 MHz. This is the test that
// gate-level simulation runs with SDF as the at-speed check of the DC-SRAM and the array
// (task L1-7), so it is kept short: about 190 tasks.
//
// The tasks are a small random set (five error rates, k too small, texts that end before the
// pattern, a few texts of 1000 and 9000 bases) and the FILTER corner cases (all 64 levels at
// m = 64, texts of 4096 and 4097 bases across two DC-SRAM banks). They are sent back to back,
// first with the host always ready, then with random stalls on both streams. Every result is
// the C model's. LAST_CYCLES of the last task and DC_CYCLES are printed for the summary.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  genasm_chip_harness h ();

  genasm_case cases[$];

  // 1 while the representative workload runs: the back-to-back tasks without stalls. Gate-level
  // simulation records switching activity for the power analysis in this window only
  // (flow/gls/run.sh, ACTIVITY=1), so that reset, PLL lock and the SPI reads are left out.
  bit gls_activity = 1'b0;

  task automatic load_set(input string dir);
    string      names[$];
    genasm_case c;
    read_case_names(dir, names);
    foreach (names[x]) begin
      c = new();
      if (c.load(dir, names[x])) cases.push_back(c);
    end
  endtask

  task automatic run_all(input int unsigned si_stall, input int unsigned so_stall);
    int unsigned order[];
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

  initial tb_watchdog(100ms);

  initial begin
    logic [31:0] dc_cycles;
    realtime     t0;

    load_set("vectors_filter");
    load_set("vectors_window");
    load_set("vectors_corners");
    $display("%0d cases", cases.size());
    `CHECK_TRUE(cases.size() >= 150);

    h.power_up(0);
    h.spi_expect(h.A_ID, h.ID_VALUE, "(ID)");
    h.spi_expect(h.A_STATUS, h.idle_status(), "(STATUS)");

    t0 = $realtime;
    gls_activity = 1'b1;
    run_all(0, 0);
    gls_activity = 1'b0;
    $display("%0d tasks back to back at 1 GHz / 100 MHz in %0.1f us", cases.size(), ($realtime - t0) / 1000.0);
    run_all(25, 25);

    `CHECK_EQ(h.n_results, 2 * cases.size());
    h.spi_expect(h.A_TASKS_IN, 2 * cases.size(), "(TASKS_IN)");
    h.spi_expect(h.A_TASKS_OUT, 2 * cases.size(), "(TASKS_OUT)");
    h.spi_expect(h.A_SYNC_DROPS, 32'h0, "(SYNC_DROPS)");
    h.spi_expect(h.A_REJECTS, 32'h0, "(REJECTS)");
    h.spi_expect(h.A_STATUS, h.idle_status(), "(STATUS at the end)");
    h.spi_read(h.A_DC_CYCLES, dc_cycles);
    $display("%0d result records: %0d hits, %0d misses; %0d core cycles with a task in the runner", h.n_results,
             h.n_hits, h.n_misses, dc_cycles);
    `CHECK_TRUE(h.n_hits > 250 && h.n_misses > 30);
    tb_finish();
  end

endmodule
