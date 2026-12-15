// verif/chip/m1_power/tb_m1_power.sv -- M3 chip test: the evaluation workloads (task L3-2,
// decision D-015). PLL mode only: the core runs at 1 GHz, the input stream at 100 MHz.
//
// The three workloads S70, L80 and T16K (workloads.sh: m = 64 and n = 70, 80 and 16384) run
// one after the other. Within a workload the tasks are sent back to back, in the order of
// their names, with the host always ready on both streams, and every result is compared with
// the C model's. For each workload the test prints one line that starts with WORKLOAD:
//   tasks, hits, misses
//   window_ns     from the first header byte to the last byte of the last result record
//   ns_per_task   window_ns / tasks, and tasks_per_s from it
//   steady_ns     the mean distance of two result records (first to last record), which leaves
//                 out the first load and so is the steady state of a long run
//   dc_cycles     DC_CYCLES after the workload minus before it, read over SPI: the core cycles
//                 with a task in the runner; util is dc_cycles per core cycle of the window
//   tasks_out     TASKS_OUT after minus before
// eval/workloads_csv.py turns these lines into results/m3/workloads.csv.
//
// gls_activity is the number of the running workload (1, 2, 3) inside its window and 0
// outside. Gate-level simulation records one activity file per workload from it (flow/gls/
// run.sh, ACTIVITY=1), without reset, PLL lock and the SPI reads between the workloads.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  genasm_chip_harness h ();

  int gls_activity = 0;

  // time of the first and of the latest result record
  realtime t_first_result = 0.0, t_last_result = 0.0;
  int unsigned results_at_start = 0;
  always @(h.n_results) begin
    t_last_result = $realtime;
    if (h.n_results == results_at_start + 1) t_first_result = $realtime;
  end

  int unsigned tasks_total = 0;

  task automatic run_workload(input int number, input string name, input int unsigned min_cases);
    genasm_case  cases[$];
    genasm_case  c;
    string       names[$];
    logic [31:0] dc0, dc1, out0, out1;
    int unsigned hits0, misses0, target;
    realtime     t0, window;

    read_case_names({"vectors_", name}, names);
    foreach (names[x]) begin
      c = new();
      if (c.load({"vectors_", name}, names[x])) cases.push_back(c);
    end
    `CHECK_TRUE(cases.size() >= min_cases);
    foreach (cases[x]) `CHECK_TRUE(cases[x].is_filter && cases[x].m == 64);

    h.spi_read(h.A_DC_CYCLES, dc0);
    h.spi_read(h.A_TASKS_OUT, out0);
    hits0            = h.n_hits;
    misses0          = h.n_misses;
    results_at_start = h.n_results;
    target           = h.n_results + cases.size();

    @(posedge h.stream_clk);
    t0           = $realtime;
    gls_activity = number;
    fork
      begin
        wait (h.n_results == target);
        gls_activity = 0;
      end
    join_none
    foreach (cases[x]) h.run_case(cases[x]);
    h.wait_results();
    `CHECK_EQ(h.n_results, target);
    `CHECK_EQ(gls_activity, 0);
    disable fork;
    gls_activity = 0;
    window = t_last_result - t0;

    h.spi_read(h.A_DC_CYCLES, dc1);
    h.spi_read(h.A_TASKS_OUT, out1);
    `CHECK_EQ(out1 - out0, cases.size());
    $display("WORKLOAD %s tasks=%0d hits=%0d misses=%0d n=%0d k=%0d window_ns=%0.1f ns_per_task=%0.2f tasks_per_s=%0.0f steady_ns=%0.2f dc_cycles=%0d util=%0.4f tasks_out=%0d",
             name, cases.size(), h.n_hits - hits0, h.n_misses - misses0, cases[0].n, cases[0].k, window,
             window / cases.size(), 1.0e9 * cases.size() / window,
             (t_last_result - t_first_result) / (cases.size() - 1), dc1 - dc0, real'(dc1 - dc0) / window,
             out1 - out0);
    tasks_total += cases.size();
  endtask

  initial tb_watchdog(100ms);

  initial begin
    h.power_up(0);
    h.spi_expect(h.A_ID, h.ID_VALUE, "(ID)");
    h.spi_expect(h.A_STATUS, h.idle_status(), "(STATUS)");

    run_workload(1, "S70", 100);
    run_workload(2, "L80", 100);
    run_workload(3, "T16K", 5);

    h.spi_expect(h.A_TASKS_IN, tasks_total, "(TASKS_IN)");
    h.spi_expect(h.A_TASKS_OUT, tasks_total, "(TASKS_OUT)");
    h.spi_expect(h.A_SYNC_DROPS, 32'h0, "(SYNC_DROPS)");
    h.spi_expect(h.A_REJECTS, 32'h0, "(REJECTS)");
    h.spi_expect(h.A_STATUS, h.idle_status(), "(STATUS at the end)");
    $display("%0d result records: %0d hits, %0d misses", h.n_results, h.n_hits, h.n_misses);
    tb_finish();
  end

endmodule
