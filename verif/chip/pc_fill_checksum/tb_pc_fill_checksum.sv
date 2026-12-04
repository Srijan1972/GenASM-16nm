// verif/chip/pc_fill_checksum/tb_pc_fill_checksum.sv -- M0 chip test: the fill and checksum
// operations (task L-7). Runs once in bypass mode and once in PLL mode. In PLL mode the
// operations write and read the SRAM on consecutive 1 GHz cycles; this is the test that
// gate-level simulation runs as the at-speed check of the SRAM paths (L-9).
//
// Expected values come from the LFSR model in the harness (spec 3.1):
//   fill      row r = the LFSR after r steps from {SCRATCH, 32'hFFFF_FFFF};
//   checksum  XOR of the 128 rows as they are in the SRAM.
//
//   1. fill alone: all 128 rows read back over SPI equal the model; CHECKSUM is untouched.
//   2. checksum alone equals the model; after one row is changed over SPI it follows the
//      change (it reads the SRAM, it does not recompute the LFSR).
//   3. fill and checksum started by one write (fill runs first), for several seeds.
//   4. STATUS: done is set after an operation, busy is clear; CTRL start bits read 0 again;
//      lfsr_en and the heartbeat select written together with a start bit are kept.
//   5. Bypass mode only, where an operation (128 cycles of 40 ns) outlasts an SPI transaction:
//      behavior while busy. CTRL reads the running/pending bits, STATUS reads busy = 1 and
//      done = 0, SRAM writes are dropped, SRAM reads return 0, SCRATCH can be written, and a
//      second start is ignored.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  pc_chip_harness h ();

  logic [63:0] rows [128];  // expected SRAM contents

  function automatic logic [63:0] xor_rows();
    logic [63:0] x;
    x = '0;
    foreach (rows[r]) x ^= rows[r];
    return x;
  endfunction

  task automatic check_rows(input string what);
    logic [63:0] row;
    for (int r = 0; r < 128; r++) begin
      h.sram_read_row(r, row);
      genasm_tb_pkg::check_eq($sformatf("%s: SRAM row %0d", what, r), 512'(row), 512'(rows[r]));
    end
  endtask

  task automatic check_checksum(input logic [63:0] expected, input string what);
    h.spi_expect(h.A_CHECKSUM_LO, expected[31:0],  {"(CHECKSUM_LO, ", what, ")"});
    h.spi_expect(h.A_CHECKSUM_HI, expected[63:32], {"(CHECKSUM_HI, ", what, ")"});
  endtask

  // STATUS with the strap bits of the current mode.
  function automatic logic [31:0] status_value(input bit busy, input bit done);
    return {28'h0, done, busy, h.pll_bypass, !h.pll_bypass};
  endfunction

  task automatic run_mode(input bit bypass);
    logic [31:0] seed, data;
    logic [63:0] sum, unused;

    $display("---- %s mode", bypass ? "bypass" : "PLL");
    h.t_gap = 1000.0;
    h.power_up(bypass);
    h.spi_expect(h.A_STATUS, status_value(0, 0), "(STATUS after reset)");
    check_checksum(64'h0, "after reset");

    // 1. fill alone
    seed = $urandom();
    h.spi_write(h.A_SCRATCH, seed);
    h.spi_write(h.A_CTRL, h.CTRL_FILL);
    h.wait_done();
    h.spi_expect(h.A_STATUS, status_value(0, 1), "(STATUS after fill)");
    h.spi_expect(h.A_CTRL, 32'h0, "(CTRL after fill)");
    h.spi_expect(h.A_SCRATCH, seed, "(SCRATCH after fill)");
    sum = h.fill_model(seed, rows);
    check_rows("fill");
    check_checksum(64'h0, "after fill alone");

    // 2. checksum alone, then again with one row changed over SPI
    h.spi_write(h.A_CTRL, h.CTRL_CHECKSUM);
    h.wait_done();
    h.spi_expect(h.A_STATUS, status_value(0, 1), "(STATUS after checksum)");
    check_checksum(sum, "after fill");
    rows[93] = {$urandom(), $urandom()};
    h.sram_write_row(93, rows[93]);
    h.spi_write(h.A_CTRL, h.CTRL_CHECKSUM);
    h.wait_done();
    check_checksum(xor_rows(), "one row changed");
    rows[0][0]     = ~rows[0][0];      // one bit in the first row and one in the last
    rows[127][63]  = ~rows[127][63];
    h.sram_write_row(0, rows[0]);
    h.sram_write_row(127, rows[127]);
    h.spi_write(h.A_CTRL, h.CTRL_CHECKSUM);
    h.wait_done();
    check_checksum(xor_rows(), "first and last row changed");

    // 3. fill + checksum by one write, several seeds; 4. the other CTRL bits are kept
    for (int n = 0; n < 5; n++) begin
      case (n)
        0: seed = 32'h0000_0000;
        1: seed = 32'hFFFF_FFFF;
        default: seed = $urandom();
      endcase
      h.spi_write(h.A_SCRATCH, seed);
      h.spi_write(h.A_CTRL, h.CTRL_FILL | h.CTRL_CHECKSUM | (n == 4 ? 32'h31 : 32'h0));
      h.wait_done();
      sum = h.fill_model(seed, rows);
      check_checksum(sum, $sformatf("fill + checksum, seed %h", seed));
      if (n == 4) begin
        h.spi_expect(h.A_CTRL, 32'h31, "(CTRL: lfsr_en and heartbeat select kept)");
        h.spi_write(h.A_CTRL, 32'h0);
      end else begin
        h.spi_expect(h.A_CTRL, 32'h0, "(CTRL after fill + checksum)");
      end
    end
    check_rows("fill + checksum");

    // 5. behavior while busy
    if (bypass) begin
      // One transaction every 2.38 us; fill runs for 5.12 us, then checksum for 5.24 us.
      h.t_gap = 16.0 * h.core_period();
      seed = $urandom();
      h.spi_write(h.A_SCRATCH, seed);
      h.spi_write(h.A_CTRL, h.CTRL_FILL | h.CTRL_CHECKSUM);
      h.spi_cmd(h.OP_READ, h.A_CTRL, '0, data);            // during fill
      h.spi_cmd(h.OP_READ, h.A_STATUS, '0, data);          // during fill
      `CHECK_EQ(data, h.CTRL_FILL | h.CTRL_CHECKSUM);      //   CTRL: fill running, checksum pending
      h.spi_cmd(h.OP_WRITE, 10'h000, 32'hBAD0_BAD0, data); // during checksum: dropped
      `CHECK_EQ(data, status_value(1, 0));                 //   STATUS: busy, not done
      h.spi_cmd(h.OP_READ, 10'h001, '0, data);             // during checksum: reads 0
      h.spi_cmd(h.OP_READ, h.A_CTRL, '0, data);            // after both
      `CHECK_EQ(data, 32'h0);                              //   the SRAM read while busy
      h.spi_cmd(h.OP_NOP, '0, '0, data);
      `CHECK_EQ(data, 32'h0);                              //   CTRL: nothing running
      h.t_gap = 1000.0;
      h.wait_done();
      sum = h.fill_model(seed, rows);
      check_checksum(sum, "after commands while busy");
      check_rows("after commands while busy");             // row 0 was not overwritten

      // A second start while busy is ignored; SCRATCH and the other CTRL bits are written.
      h.t_gap = 16.0 * h.core_period();
      h.spi_write(h.A_CTRL, h.CTRL_FILL);                  // same seed: same contents
      h.spi_write(h.A_SCRATCH, ~seed);                     // during fill
      h.spi_write(h.A_CTRL, h.CTRL_FILL | h.CTRL_CHECKSUM | 32'h20); // during fill: no restart
      h.t_gap = 1000.0;
      h.wait_done();
      h.spi_expect(h.A_CTRL, 32'h20, "(CTRL written while busy)");
      h.spi_expect(h.A_SCRATCH, ~seed, "(SCRATCH written while busy)");
      check_checksum(sum, "no checksum was started");
      check_rows("second start ignored");                  // still the first seed's data
      h.spi_write(h.A_CTRL, 32'h0);

      // done is cleared when the next operation starts
      h.spi_expect(h.A_STATUS, status_value(0, 1), "(STATUS before the next operation)");
      h.t_gap = 16.0 * h.core_period();
      h.spi_write(h.A_CTRL, h.CTRL_CHECKSUM);
      h.spi_cmd(h.OP_READ, h.A_STATUS, '0, data);
      h.spi_cmd(h.OP_NOP, '0, '0, data);
      `CHECK_EQ(data, status_value(1, 0));
      h.t_gap = 1000.0;
      h.wait_done();
      check_checksum(sum, "checksum again");
    end
  endtask

  initial tb_watchdog(20ms);

  initial begin
    run_mode(1);
    run_mode(0);
    tb_finish();
  end

endmodule
