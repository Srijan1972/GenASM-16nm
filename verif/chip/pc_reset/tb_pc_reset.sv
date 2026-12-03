// verif/chip/pc_reset/tb_pc_reset.sv -- M0 chip test: resets and broken transactions
// (task L-7). Runs once in bypass mode and once in PLL mode.
//
//   1. Transactions cut short (cs_n rises after 1, 20 or 43 bits) are discarded: no register
//      changes, and the next response is still that of the last complete command (spec 3.0).
//   2. rst_n asserted in the middle of a transaction, at several bit positions and in both
//      sclk phases: after the reset the first response is all zeros, SCRATCH and CTRL are 0,
//      STATUS shows no operation, and the SPI works. SRAM contents are undefined after any
//      reset (spec 6.2: the SRAM inputs clear asynchronously), so the test does not read what
//      it wrote before the reset; it checks that rows written after the reset read back.
//   3. rst_n asserted while a fill runs (bypass mode, where a fill outlasts a transaction):
//      the chip comes back idle and a new fill + checksum gives the right result.
//   4. PLL mode: the core alone is reset when the PLL loses lock while rst_n stays 1
//      (spec 6.2 "Core-only reset"). The SPI side keeps its request toggle, so the last
//      command is executed once more if an odd number of commands was sent since rst_n, and
//      not otherwise. Both cases are checked, and that the protocol works afterwards.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  pc_chip_harness h ();

  logic [63:0] rows [128];

  function automatic logic [31:0] idle_status();
    return {30'h0, h.pll_bypass, !h.pll_bypass};
  endfunction

  // Registers after a reset, and the SPI is alive.
  task automatic check_after_reset(input string what);
    h.spi_expect(h.A_SCRATCH, 32'h0, {"(SCRATCH ", what, ")"}); // first response: zeros (harness)
    h.spi_expect(h.A_CTRL, 32'h0, {"(CTRL ", what, ")"});
    h.spi_expect(h.A_STATUS, idle_status(), {"(STATUS ", what, ")"});
    h.spi_expect(h.A_LFSR, 32'h1, {"(LFSR ", what, ")"});
    h.spi_expect(h.A_CHECKSUM_LO, 32'h0, {"(CHECKSUM_LO ", what, ")"});
    h.spi_expect(h.A_CHECKSUM_HI, 32'h0, {"(CHECKSUM_HI ", what, ")"});
    h.spi_expect(h.A_ID, h.ID_VALUE, {"(ID ", what, ")"});
  endtask

  task automatic short_transactions();
    logic [43:0] rsp;
    int          lengths [5] = '{1, 20, 43, 30, 2};

    h.spi_write(h.A_SCRATCH, 32'hCAFE_F00D);
    foreach (lengths[n]) begin
      h.spi_xfer_raw({h.OP_WRITE, h.A_SCRATCH, 32'hFFFF_0000 + 32'(n)}, rsp, lengths[n]);
      // the bits that were clocked out belong to the echo of the last complete command
      for (int b = 0; b < lengths[n]; b++)
        `CHECK_EQ(rsp[43 - b], 1'({h.OP_WRITE, h.A_SCRATCH, 32'hCAFE_F00D} >> (43 - b)));
    end
    // still the echo of the write (checked by the harness), and SCRATCH is unchanged
    h.spi_expect(h.A_SCRATCH, 32'hCAFE_F00D, "(SCRATCH after short transactions)");
    // a short transaction between a read and the transaction that fetches its data
    begin
      logic [31:0] data;
      h.spi_cmd(h.OP_READ, h.A_ID, '0, data);
      h.spi_xfer_raw({h.OP_WRITE, h.A_SCRATCH, 32'h1}, rsp, 43);
      h.spi_cmd(h.OP_NOP, '0, '0, data);
      `CHECK_EQ(data, h.ID_VALUE);
    end
    h.spi_expect(h.A_SCRATCH, 32'hCAFE_F00D, "(SCRATCH after short transactions)");
  endtask

  task automatic reset_mid_transaction(input bit bypass);
    logic [43:0] rsp;
    logic [63:0] row;
    real         when_ns [6];

    // in units of the sclk period after cs_n falls: early, middle, the last bits, both phases
    when_ns = '{0.2, 7.6, 20.1, 42.7, 43.6, 44.2};

    foreach (when_ns[n]) begin
      rows[5]  = {$urandom(), $urandom()};
      rows[70] = {$urandom(), $urandom()};
      h.sram_write_row(5, rows[5]);
      h.sram_write_row(70, rows[70]);
      h.spi_write(h.A_SCRATCH, 32'hFACE_0000 + 32'(n));
      h.spi_write(h.A_CTRL, 32'h51);              // LFSR running, heartbeat select 5

      if ($realtime < h.t_cs_ok) #(h.t_cs_ok - $realtime);
      fork
        h.spi_xfer_raw({h.OP_WRITE, h.A_SCRATCH, 32'hBAD0_0BAD}, rsp);
        begin
          #(when_ns[n] * h.sclk_period + 0.007);
          h.rst_n = 1'b0;
        end
      join
      #50.0;
      `CHECK_EQ(h.spi_miso, 1'b0);
      `CHECK_EQ(h.heartbeat, 1'b0);
      h.assert_reset(bypass);
      h.release_reset();
      check_after_reset($sformatf("after reset %0.1f sclk periods into a transaction", when_ns[n]));
      // The SRAM is usable again: written after the reset, it reads back (spec 6.2).
      rows[5]  = {$urandom(), $urandom()};
      rows[70] = {$urandom(), $urandom()};
      h.sram_write_row(5, rows[5]);
      h.sram_write_row(70, rows[70]);
      h.sram_read_row(5, row);
      `CHECK_EQ(row, rows[5]);
      h.sram_read_row(70, row);
      `CHECK_EQ(row, rows[70]);
    end
  endtask

  task automatic reset_during_fill();
    logic [31:0] seed;
    logic [63:0] sum;

    h.spi_write(h.A_SCRATCH, 32'h1234_5678);
    h.spi_write(h.A_CTRL, h.CTRL_FILL | h.CTRL_CHECKSUM);
    #2000.0;                                      // about 50 of the 128 rows written
    h.rst_n = 1'b0;
    h.assert_reset(1);
    h.release_reset();
    check_after_reset("after reset during a fill");

    seed = $urandom();
    h.spi_write(h.A_SCRATCH, seed);
    h.spi_write(h.A_CTRL, h.CTRL_FILL | h.CTRL_CHECKSUM);
    h.wait_done();
    sum = h.fill_model(seed, rows);
    h.spi_expect(h.A_CHECKSUM_LO, sum[31:0], "(CHECKSUM_LO after reset during a fill)");
    h.spi_expect(h.A_CHECKSUM_HI, sum[63:32], "(CHECKSUM_HI after reset during a fill)");
  endtask

  // Drops the PLL lock with rst_n = 1 and waits until the core runs again.
  task automatic lose_lock();
    #0.013;
    h.pll_pd = 1'b1;
    #(h.T_RESET);
    `CHECK_EQ(h.pll_lock, 1'b0);
    `CHECK_EQ(h.heartbeat, 1'b0);
    h.pll_pd = 1'b0;
    h.wait_lock();
    #(20.0 * h.PLL_PERIOD + h.sclk_period);
    h.t_cs_ok = $realtime;
  endtask

  task automatic core_only_reset();
    logic [31:0] value;

    for (int n = 0; n < 4; n++) begin
      bit replay;
      // n even: an odd number of commands since rst_n, the last one a write to SCRATCH
      value = 32'h600D_0000 + 32'(n);
      if ((h.n_commands % 2 == 1) == (n % 2 == 0)) h.spi_nop();
      h.spi_write(h.A_SCRATCH, value);
      replay = (h.n_commands % 2 == 1);
      `CHECK_EQ(replay, n % 2 == 0);

      lose_lock();

      if (replay) begin
        // The write ran again after the core reset: SCRATCH has the value, and the response
        // is the echo of that write (the harness still expects it).
        h.spi_expect(h.A_SCRATCH, value, "(SCRATCH: last command replayed after a core-only reset)");
      end else begin
        h.expect_reset_response();
        h.spi_expect(h.A_SCRATCH, 32'h0, "(SCRATCH: nothing replayed after a core-only reset)");
      end
      h.spi_expect(h.A_CTRL, 32'h0, "(CTRL after a core-only reset)");
      h.spi_expect(h.A_STATUS, 32'h1, "(STATUS after a core-only reset)");
      h.spi_expect(h.A_ID, h.ID_VALUE, "(ID after a core-only reset)");
      // the protocol is consistent again: a write and its read-back
      h.spi_write(h.A_SCRATCH, ~value);
      h.spi_expect(h.A_SCRATCH, ~value, "(SCRATCH after a core-only reset)");
      h.spi_write(h.A_CTRL, 32'h1);               // something for the next core reset to clear
    end
  endtask

  task automatic run_mode(input bit bypass);
    $display("---- %s mode", bypass ? "bypass" : "PLL");
    h.t_gap = 1000.0;
    h.power_up(bypass);
    check_after_reset("after power-up");
    short_transactions();
    reset_mid_transaction(bypass);
    if (bypass) reset_during_fill();
    else        core_only_reset();
    short_transactions();
  endtask

  initial tb_watchdog(20ms);

  initial begin
    run_mode(1);
    run_mode(0);
    tb_finish();
  end

endmodule
