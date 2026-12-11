// verif/chip/m1_smoke/tb_m1_smoke.sv -- M1 chip test: registers and a first few tasks
// (task L1-4). Everything goes through the pads. Runs once in bypass mode (core on the 25 MHz
// reference clock) and once in PLL mode (1 GHz). Passing this test gates the m1-rtl-v1 tag.
//
// Checks, against docs/spec/spec.md sections 3.2 and 4:
//   * ID reads "GEN1", CONFIG reads the build's NUM_PE, PAT_MAX and TEXT_MAX, SCRATCH reads
//     back, STATUS shows idle and the straps, the counters are 0 after reset;
//   * the paper's Figure 3 example and a no-match case, as FILTER and as WINDOW tasks, and a
//     few random pairs in each mode: the result record of every task equals the C model's
//     (edit distance, or no match), with the task's tag, in the order sent;
//   * TASKS_IN and TASKS_OUT count the tasks, LAST_RESULT holds the last record, LAST_CYCLES is
//     about n + 70 (spec 4.5), STATUS is idle again, SYNC_DROPS and REJECTS stay 0;
//   * CTRL.clear clears the counters.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  genasm_chip_harness h ();

  int unsigned tasks_total = 0;

  task automatic registers(input bit bypass);
    logic [31:0] data;

    h.spi_expect(h.A_ID, h.ID_VALUE, "(ID)");
    h.spi_expect(h.A_CONFIG, h.CONFIG_VALUE, "(CONFIG)");
    h.spi_expect(h.A_STATUS, h.idle_status(), "(STATUS after reset)");
    h.spi_expect(h.A_SCRATCH, 32'h0, "(SCRATCH after reset)");
    h.spi_write(h.A_SCRATCH, 32'hA5C3_0FF0);
    h.spi_expect(h.A_SCRATCH, 32'hA5C3_0FF0, "(SCRATCH)");
    h.spi_write(h.A_ID, 32'hFFFF_FFFF);
    h.spi_expect(h.A_ID, h.ID_VALUE, "(ID after a write)");
    for (int a = 10'h105; a <= 10'h10B; a++) h.spi_expect(10'(a), 32'h0, "(counter after reset)");
    h.spi_expect(10'h10C, 32'h0, "(unmapped)");
    h.spi_write(h.A_CTRL, 32'h0000_0350);            // bank 3, heartbeat select 5
    h.spi_expect(h.A_CTRL, 32'h0000_0350, "(CTRL)");
    h.spi_write(h.A_CTRL, 32'h0);
  endtask

  // Every case of one vector directory, one task after the other, each checked on its own.
  task automatic run_set(input string dir);
    string       names[$];
    genasm_case  c;
    logic [31:0] cycles, last;

    read_case_names(dir, names);
    `CHECK_TRUE(names.size() >= 8);
    foreach (names[x]) begin
      c = new();
      if (!c.load(dir, names[x])) continue;
      h.run_case(c);
      h.wait_results();
      tasks_total++;

      h.spi_expect(h.A_TASKS_IN, tasks_total, "(TASKS_IN)");
      h.spi_expect(h.A_TASKS_OUT, tasks_total, "(TASKS_OUT)");
      h.spi_read(h.A_LAST_RESULT, last);
      `CHECK_EQ(last, {8'h0, h.last_result.tag, 6'b0, h.last_result.status, h.last_result.ed});
      h.spi_read(h.A_LAST_CYCLES, cycles);
      $display("%-8s %-6s n=%0d m=%0d k=%0d: status %0d, ed %0d, %0d core cycles", c.name,
               c.is_filter ? "FILTER" : "WINDOW", c.n, c.m, c.k, h.last_result.status, h.last_result.ed, cycles);
      // spec 4.5: about n + 70 cycles
      `CHECK_TRUE(cycles >= c.n + 64 && cycles <= c.n + 80);
    end
  endtask

  task automatic run_mode(input bit bypass);
    logic [31:0] data;
    $display("---- %s mode", bypass ? "bypass" : "PLL");
    h.power_up(bypass);
    tasks_total = 0;
    registers(bypass);

    run_set("vectors_filter");
    run_set("vectors_window");

    h.spi_expect(h.A_STATUS, h.idle_status(), "(STATUS after the tasks)");
    h.spi_expect(h.A_SYNC_DROPS, 32'h0, "(SYNC_DROPS)");
    h.spi_expect(h.A_REJECTS, 32'h0, "(REJECTS)");
    h.spi_read(h.A_DC_CYCLES, data);
    `CHECK_TRUE(data > 16 * 64);

    h.spi_write(h.A_CTRL, h.CTRL_CLEAR);
    h.spi_expect(h.A_CTRL, 32'h0, "(CTRL after clear)");
    h.spi_expect(h.A_TASKS_IN, 32'h0, "(TASKS_IN after clear)");
    h.spi_expect(h.A_TASKS_OUT, 32'h0, "(TASKS_OUT after clear)");
    h.spi_expect(h.A_DC_CYCLES, 32'h0, "(DC_CYCLES after clear)");
  endtask

  initial tb_watchdog(20ms);

  initial begin
    run_mode(1);
    run_mode(0);
    `CHECK_TRUE(h.n_results == 32);
    `CHECK_TRUE(h.n_hits >= 20 && h.n_misses >= 4);
    $display("%0d result records: %0d hits, %0d misses", h.n_results, h.n_hits, h.n_misses);
    tb_finish();
  end

endmodule
