// verif/chip/pc_sram/tb_pc_sram.sv -- M0 chip test: the SRAM through SPI (task L-7).
// Runs once in bypass mode and once in PLL mode (1 GHz core clock).
//
// The 128 x 64 SRAM is addressed as 256 32-bit halves at 0x000-0x0FF (spec 3.1):
// addr[7:1] = row, addr[0] = half (0 = bits 31:0, 1 = bits 63:32).
//   1. Write all 256 halves with random data, lower half first, and read all of them back.
//   2. Rewrite only the lower halves, then only the upper halves in reverse row order, reading
//      everything back each time: writing one half must not change the other (write mask),
//      and no row may alias another (address decode).
//   3. Address patterns: each row holds its own number, walking-one data in one row.
//   4. Back-to-back reads and writes at the smallest gap the spec allows.
// The reads are pipelined: each read command returns the data of the previous one, so every
// transaction carries data and the echo check of the harness covers all of them.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  pc_chip_harness h ();

  logic [31:0] model [256];  // expected contents, by half

  task automatic write_half(input int a, input logic [31:0] data);
    h.spi_write(10'(a), data);
    model[a] = data;
  endtask

  // Reads all 256 halves and compares them with the model.
  task automatic read_all(input string what);
    logic [31:0] data;
    for (int a = 0; a <= 256; a++) begin
      if (a < 256) h.spi_cmd(h.OP_READ, 10'(a), '0, data);
      else         h.spi_cmd(h.OP_NOP, '0, '0, data);
      if (a > 0)
        genasm_tb_pkg::check_eq($sformatf("%s: SRAM half %0h", what, a - 1), 512'(data), 512'(model[a - 1]));
    end
  endtask

  task automatic run_mode(input bit bypass);
    logic [31:0] data;
    logic [63:0] row;
    $display("---- %s mode", bypass ? "bypass" : "PLL");
    h.t_gap = 1000.0;
    h.power_up(bypass);

    // 1. all halves
    for (int a = 0; a < 256; a++) write_half(a, $urandom());
    read_all("first pass");

    // 2. one half at a time
    for (int a = 0; a < 256; a += 2) write_half(a, $urandom());
    read_all("lower halves rewritten");
    for (int a = 255; a > 0; a -= 2) write_half(a, $urandom());
    read_all("upper halves rewritten");

    // 3. address in data, then a walking one through one row
    for (int a = 0; a < 256; a++) write_half(a, {8'(a), 8'(~a), 8'(a), 8'(~a)});
    read_all("address pattern");
    for (int b = 0; b < 64; b++) begin
      write_half(2 * 77,     b < 32 ? 32'h1 << b : 32'h0);
      write_half(2 * 77 + 1, b < 32 ? 32'h0 : 32'h1 << (b - 32));
      h.sram_read_row(77, row);
      `CHECK_EQ(row, 64'h1 << b);
    end
    read_all("after the walking one");

    // 4. smallest gap: mixed reads and writes of random halves
    h.t_gap = 16.0 * h.core_period();
    for (int n = 0; n < 300; n++) begin
      int a;
      a = $urandom_range(255);
      if ($urandom_range(1)) write_half(a, $urandom());
      else begin
        h.spi_read(10'(a), data);
        genasm_tb_pkg::check_eq($sformatf("smallest gap: SRAM half %0h", a), 512'(data), 512'(model[a]));
      end
    end
    read_all("smallest gap");
  endtask

  initial tb_watchdog(20ms);

  initial begin
    run_mode(1);
    run_mode(0);
    tb_finish();
  end

endmodule
