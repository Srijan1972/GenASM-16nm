// verif/common/pc_chip_harness.sv -- the M0 pipe-cleaner chip (pc_top) with a host model:
// reference clock, reset and PLL straps, and an SPI host (BFM). Shared by every test in
// verif/chip/ and meant to be reused unchanged for gate-level simulation (L-9): the chip is
// driven and observed through its pads only.
//
// A test instantiates it as `h` and calls its tasks:
//
//   pc_chip_harness h ();
//   initial begin
//     h.power_up(.bypass(1));           // reset, straps, wait until the core runs
//     h.spi_write(h.A_SCRATCH, 32'h1234_5678);
//     h.spi_read(h.A_SCRATCH, data);
//     ...
//   end
//
// SPI protocol: docs/spec/spec.md section 3.0. The response to a command arrives during the
// next transaction, so the harness remembers what the next response must be and checks it:
// the echoed op and address always, the data when it is known (the write data of a write, 0
// for a no-op). Read data is returned to the test.
//
// PLL mode needs the PLL model's 3 us lock time or the simulation takes very long: give xrun
//   -defparam tb.h.dut.u_clk_rst_gen.u_pll.PseudoMode=1
// (the test's xrun.args), as spec section 6.2 describes.

`include "genasm_tb_macros.svh"

module pc_chip_harness;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  // ---------------------------------------------------------------- register map (spec 3.1)
  localparam logic [9:0] A_ID          = 10'h100;
  localparam logic [9:0] A_SCRATCH     = 10'h101;
  localparam logic [9:0] A_LFSR        = 10'h102;
  localparam logic [9:0] A_STATUS      = 10'h103;
  localparam logic [9:0] A_CTRL        = 10'h104;
  localparam logic [9:0] A_CHECKSUM_LO = 10'h105;
  localparam logic [9:0] A_CHECKSUM_HI = 10'h106;

  localparam logic [31:0] ID_VALUE = 32'h4745_4E30;  // "GEN0"

  // STATUS and CTRL bits
  localparam int ST_LOCK = 0, ST_BYPASS = 1, ST_BUSY = 2, ST_DONE = 3;
  localparam logic [31:0] CTRL_LFSR_EN = 32'h1, CTRL_FILL = 32'h2, CTRL_CHECKSUM = 32'h4;

  `include "chip_host.svh"

  pc_top dut (
    .ref_clk   (ref_clk),
    .rst_n     (rst_n),
    .pll_bypass(pll_bypass),
    .pll_pd    (pll_pd),
    .spi_sclk  (spi_sclk),
    .spi_cs_n  (spi_cs_n),
    .spi_mosi  (spi_mosi),
    .spi_miso  (spi_miso),
    .pll_lock  (pll_lock),
    .heartbeat (heartbeat)
  );

  // ---------------------------------------------------------------- models of chip functions

  // The chip's LFSR (spec 3.1): x^64 + x^63 + x^61 + x^60 + 1.
  function automatic logic [63:0] lfsr_step(logic [63:0] s);
    return {s[62:0], s[63] ^ s[62] ^ s[60] ^ s[59]};
  endfunction

  // What `fill` writes for a given SCRATCH value: row r gets the LFSR after r steps from the
  // seed {SCRATCH, 32'hFFFF_FFFF}. Also returns the XOR of all rows (what `checksum` computes).
  function automatic logic [63:0] fill_model(input logic [31:0] scratch, output logic [63:0] rows[128]);
    logic [63:0] s, x;
    s = {scratch, 32'hFFFF_FFFF};
    x = '0;
    for (int r = 0; r < 128; r++) begin
      rows[r] = s;
      x      ^= s;
      s       = lfsr_step(s);
    end
    return x;
  endfunction

  // ---------------------------------------------------------------- M0 register procedures

  // Polls STATUS until busy = 0 and done = 1; fails after `max_polls` reads.
  task automatic wait_done(input int max_polls = 50);
    logic [31:0] st;
    for (int p = 0; p < max_polls; p++) begin
      spi_read(A_STATUS, st);
      if (st[ST_BUSY] === 1'b0 && st[ST_DONE] === 1'b1) return;
    end
    tb_error("STATUS did not reach busy = 0, done = 1");
  endtask

  // Writes one 64-bit SRAM row as two halves / reads it back.
  task automatic sram_write_row(input int row, input logic [63:0] data);
    spi_write(10'(row * 2),     data[31:0]);
    spi_write(10'(row * 2 + 1), data[63:32]);
  endtask

  task automatic sram_read_row(input int row, output logic [63:0] data);
    logic [31:0] lo, hi, unused;
    spi_cmd(OP_READ, 10'(row * 2), '0, unused);
    spi_cmd(OP_READ, 10'(row * 2 + 1), '0, lo);
    spi_cmd(OP_NOP, '0, '0, hi);
    data = {hi, lo};
  endtask

endmodule
