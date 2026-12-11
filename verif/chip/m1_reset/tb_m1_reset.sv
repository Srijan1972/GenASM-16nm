// verif/chip/m1_reset/tb_m1_reset.sv -- M1 chip test: resets while the chip works (task L1-4),
// against docs/spec/spec.md section 6.2. Runs once in bypass mode and once in PLL mode.
//
// rst_n is asserted
//   * while a long task is being loaded (in the middle of its text bytes);
//   * while the array runs a 16384-base text;
//   * with results waiting because the host does not take them;
//   * at eight random instants during continuous traffic with stalls on both streams.
// PLL mode only: the PLL loses lock during traffic while rst_n stays 1, which resets the core
// and the stream domain together (the "core-only reset"), twice.
//
// After every reset: the first SPI response is all zeros, ID and CONFIG read, SCRATCH, CTRL and
// all counters are 0, STATUS is idle, no result record of a task from before the reset
// appears, and new tasks through both task slots give the C model's results. SRAM contents are
// undefined after a reset, and every task writes its text before the array reads it.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  genasm_chip_harness h ();

  genasm_case cases[$];
  genasm_case short_cases[$];
  int unsigned n_resets = 0;

  task automatic load_set(input string dir);
    string      names[$];
    genasm_case c;
    read_case_names(dir, names);
    foreach (names[x]) begin
      c = new();
      if (c.load(dir, names[x])) begin
        cases.push_back(c);
        if (c.n <= 200) short_cases.push_back(c);
      end
    end
  endtask

  function automatic genasm_case find(input string name);
    foreach (cases[x]) if (cases[x].name == name) return cases[x];
    tb_error({"no case ", name});
    return null;
  endfunction

  task automatic send_short();
    h.run_case(short_cases[$urandom_range(short_cases.size() - 1)], 8'($urandom()));
  endtask

  // The chip is as after power-up, and works: five tasks, so both slots are used more than once.
  task automatic check_after_reset(input string what);
    int unsigned results_before;
    h.spi_expect(h.A_SCRATCH, 32'h0, {"(SCRATCH ", what, ")"});   // first response: zeros (harness)
    h.spi_expect(h.A_ID, h.ID_VALUE, {"(ID ", what, ")"});
    h.spi_expect(h.A_CONFIG, h.CONFIG_VALUE, {"(CONFIG ", what, ")"});
    h.spi_expect(h.A_CTRL, 32'h0, {"(CTRL ", what, ")"});
    h.spi_expect(h.A_STATUS, h.idle_status(), {"(STATUS ", what, ")"});
    for (int a = 10'h105; a <= 10'h10B; a++) h.spi_expect(10'(a), 32'h0, {"(counter ", what, ")"});
    `CHECK_EQ(h.n_results, 0);                                   // nothing from before the reset

    results_before = h.n_results;
    repeat (5) send_short();
    h.wait_results();
    `CHECK_EQ(h.n_results, results_before + 5);
    h.spi_expect(h.A_TASKS_IN, 5, {"(TASKS_IN ", what, ")"});
    h.spi_expect(h.A_TASKS_OUT, 5, {"(TASKS_OUT ", what, ")"});
    h.spi_expect(h.A_STATUS, h.idle_status(), {"(STATUS after tasks ", what, ")"});
    // something for the next reset to clear
    h.spi_write(h.A_SCRATCH, 32'h5EED_0000 + n_resets);
    h.spi_write(h.A_CTRL, 32'h0000_0230);
  endtask

  // rst_n low now, with whatever the test was doing; then the power-up sequence.
  task automatic reset_now(input bit bypass, input string what);
    h.rst_n = 1'b0;
    disable fork;                 // the sender, if one is running
    h.stream_forget();
    h.so_enable    = 1;
    h.si_stall_pct = 0;
    h.so_stall_pct = 0;
    #50.0;
    `CHECK_EQ(h.so_valid, 1'b0);
    `CHECK_EQ(h.si_ready, 1'b0);
    `CHECK_EQ(h.heartbeat, 1'b0);
    h.assert_reset(bypass);
    h.release_reset();
    h.stream_forget();
    h.n_results = 0;
    n_resets++;
    check_after_reset(what);
  endtask

  task automatic rst_n_resets(input bit bypass);
    genasm_case c;

    // while a long task is loaded
    c = find("long_n8200");
    fork
      h.run_case(c);
    join_none
    #7_300.0;                     // about a third of its 2070 bytes
    reset_now(bypass, "after reset during a load");

    // while the array runs the longest text (656 us in bypass mode, 16 us at 1 GHz)
    c = find("long_m64_n16384");
    h.run_case(c);
    #(bypass ? 150_000.0 : 4_000.0);
    begin
      logic [31:0] st;
      h.spi_read(h.A_STATUS, st);
      if (bypass) `CHECK_EQ(st[h.ST_DC_BUSY], 1'b1);
    end
    reset_now(bypass, "after reset during a DC run");

    // with results waiting for the host
    h.so_enable = 0;
    fork
      repeat (6) send_short();
    join_none
    #(bypass ? 200_000.0 : 40_000.0);
    reset_now(bypass, "after reset with results waiting");

    // at random instants in continuous traffic with stalls
    for (int r = 0; r < 8; r++) begin
      h.si_stall_pct = 30;
      h.so_stall_pct = 50;
      fork
        forever send_short();
      join_none
      #(1_000.0 + $urandom_range(0, bypass ? 60_000 : 8_000) + 0.001 * $urandom_range(0, 999));
      reset_now(bypass, $sformatf("after reset %0d in traffic", r));
    end
  endtask

  // The PLL loses lock while rst_n = 1.
  task automatic core_only_resets();
    for (int r = 0; r < 2; r++) begin
      h.spi_nop();                // a replayed no-op answers like a reset: all zeros (spec 6.2)
      h.si_stall_pct = 20;
      h.so_stall_pct = 30;
      fork
        forever send_short();
      join_none
      #(3_000.0 + $urandom_range(0, 5_000));
      #0.013;
      h.pll_pd = 1'b1;
      disable fork;
      h.stream_forget();
      h.si_stall_pct = 0;
      h.so_stall_pct = 0;
      #(h.T_RESET);
      `CHECK_EQ(h.pll_lock, 1'b0);
      `CHECK_EQ(h.heartbeat, 1'b0);
      `CHECK_EQ(h.so_valid, 1'b0);
      `CHECK_EQ(h.si_ready, 1'b0);
      h.pll_pd = 1'b0;
      h.wait_lock();
      #(20.0 * h.PLL_PERIOD + h.sclk_period + 4.0 * h.stream_period);
      h.t_cs_ok = $realtime;
      h.stream_forget();
      h.n_results = 0;
      h.expect_reset_response();
      n_resets++;
      check_after_reset($sformatf("after core-only reset %0d", r));
    end
  endtask

  task automatic run_mode(input bit bypass);
    $display("---- %s mode", bypass ? "bypass" : "PLL");
    h.power_up(bypass);
    h.n_results = 0;
    check_after_reset("after power-up");
    rst_n_resets(bypass);
    if (!bypass) core_only_resets();
  endtask

  initial tb_watchdog(400ms);

  initial begin
    load_set("vectors_filter");
    load_set("vectors_window");
    `CHECK_TRUE(short_cases.size() >= 100);
    run_mode(1);
    run_mode(0);
    $display("%0d resets", n_resets);
    `CHECK_EQ(n_resets, 24);
    tb_finish();
  end

endmodule
