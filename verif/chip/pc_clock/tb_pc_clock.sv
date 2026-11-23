// verif/chip/pc_clock/tb_pc_clock.sv -- M0 chip test: clocks, PLL lock and the heartbeat
// (task L-7, "Done when" of S-6). Everything is observed at the pads.
//
// Bypass mode (core on the 25 MHz reference clock):
//   * heartbeat = core clock / 2^(5 + CTRL[7:4]) with 50 % duty, for several selects;
//   * STATUS shows bypass = 1 and lock = 0 while the PLL is powered down; with the PLL
//     running as well, pll_lock rises and STATUS shows it, and the core stays on ref_clk.
// PLL mode (1 GHz):
//   * while rst_n = 1 but the PLL is not locked, the core is held in reset: the heartbeat
//     does not move and pll_lock is 0;
//   * of the commands sent before lock, the first is executed after lock and later ones are
//     dropped (spec 3.0 "Overrun");
//   * after lock the heartbeat runs at 1 GHz / 2^(5 + select), STATUS shows lock = 1,
//     bypass = 0;
//   * powering the PLL down drops pll_lock and stops the heartbeat (the core is in reset).

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  pc_chip_harness h ();

  int unsigned hb_edges = 0;
  always @(h.heartbeat) hb_edges++;

  // Measures the heartbeat over `periods` periods and compares period and duty cycle with
  // the expected values for the given select.
  task automatic check_heartbeat(input int sel, input int periods = 4);
    real     expected, period, high;
    realtime t0, t1, t_fall;
    bit      timed_out;

    h.spi_write(h.A_CTRL, 32'(sel) << 4);
    h.spi_nop();                                  // the write has executed
    expected  = h.core_period() * 2.0 ** (5 + sel);
    timed_out = 0;
    fork
      begin
        fork
          begin
            @(posedge h.heartbeat);               // may be a short period: the select changed
            @(posedge h.heartbeat);
            t0 = $realtime;
            @(negedge h.heartbeat);
            t_fall = $realtime;
            repeat (periods) @(posedge h.heartbeat);
            t1 = $realtime;
          end
          begin
            #((periods + 3) * expected + 1000.0);
            timed_out = 1;
          end
        join_any
        disable fork;
      end
    join
    if (timed_out) begin
      tb_error($sformatf("heartbeat select %0d: no heartbeat (expected period %0.1f ns)", sel, expected));
      return;
    end
    period = (t1 - t0) / periods;
    high   = t_fall - t0;
    $display("heartbeat select %2d: period %0.3f ns (expected %0.3f), high for %0.3f ns", sel, period, expected, high);
    `CHECK_TRUE(period > 0.998 * expected && period < 1.002 * expected);
    `CHECK_TRUE(high > 0.49 * expected && high < 0.51 * expected);
  endtask

  task automatic bypass_mode();
    int unsigned edges;
    $display("---- bypass mode");
    h.assert_reset(1);
    `CHECK_EQ(h.heartbeat, 1'b0);
    `CHECK_EQ(h.pll_lock, 1'b0);
    h.release_reset();

    h.spi_expect(h.A_STATUS, 32'h2, "(STATUS: bypass, PLL powered down)");
    check_heartbeat(0);
    check_heartbeat(1);
    check_heartbeat(3);
    check_heartbeat(6, 2);
    check_heartbeat(0);

    // Start the PLL while the core runs on ref_clk: lock appears, the core clock does not change.
    h.pll_pd = 1'b0;
    h.wait_lock();
    #(10.0 * h.REF_PERIOD);
    `CHECK_EQ(h.pll_lock, 1'b1);
    h.spi_expect(h.A_STATUS, 32'h3, "(STATUS: bypass, PLL locked)");
    check_heartbeat(0);
    h.pll_pd = 1'b1;
    #(10.0 * h.REF_PERIOD);
    `CHECK_EQ(h.pll_lock, 1'b0);
    h.spi_expect(h.A_STATUS, 32'h2, "(STATUS: bypass, PLL powered down again)");
    h.spi_expect(h.A_ID, h.ID_VALUE, "(ID)");
  endtask

  task automatic pll_mode();
    logic [43:0] rsp;
    realtime     t_start;
    int unsigned edges;

    $display("---- PLL mode");
    h.assert_reset(0);
    `CHECK_EQ(h.heartbeat, 1'b0);
    `CHECK_EQ(h.pll_lock, 1'b0);

    // rst_n released, PLL still powered down: the core stays in reset
    edges = hb_edges;
    #0.013;
    h.rst_n   = 1'b1;
    h.t_cs_ok = $realtime + h.sclk_period;
    // Two commands before lock: the first is held and executed after lock, the second dropped.
    h.spi_write(h.A_SCRATCH, 32'h1357_9BDF);
    h.spi_xfer_raw({h.OP_WRITE, h.A_SCRATCH, 32'h0246_8ACE}, rsp);
    h.n_commands--;                               // not accepted by the chip
    `CHECK_EQ(rsp, 44'h0);                        // the core has not answered anything yet
    `CHECK_EQ(h.pll_lock, 1'b0);
    `CHECK_EQ(hb_edges, edges);

    t_start  = $realtime;
    h.pll_pd = 1'b0;
    h.wait_lock();
    $display("pll_lock rose %0.1f ns after pll_pd fell", $realtime - t_start);
    #(10.0 * h.PLL_PERIOD);
    h.t_cs_ok = $realtime;

    // The harness expects the echo of the first write here; then SCRATCH holds its data.
    h.spi_expect(h.A_SCRATCH, 32'h1357_9BDF, "(SCRATCH: the command sent before lock)");
    h.spi_expect(h.A_STATUS, 32'h1, "(STATUS: locked, not bypass)");

    check_heartbeat(0, 8);
    check_heartbeat(1, 8);
    check_heartbeat(3);
    check_heartbeat(7);
    check_heartbeat(10, 2);
    check_heartbeat(15, 1);
    check_heartbeat(0, 8);

    // PLL powered down: lock falls, the core is in reset, the heartbeat stops low
    h.pll_pd = 1'b1;
    #100.0;
    `CHECK_EQ(h.pll_lock, 1'b0);
    `CHECK_EQ(h.heartbeat, 1'b0);
    edges = hb_edges;
    #1000.0;
    `CHECK_EQ(hb_edges, edges);
  endtask

  initial tb_watchdog(20ms);

  initial begin
    bypass_mode();
    pll_mode();
    tb_finish();
  end

endmodule
