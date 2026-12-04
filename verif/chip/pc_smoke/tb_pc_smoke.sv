// verif/chip/pc_smoke/tb_pc_smoke.sv -- M0 chip test: SPI protocol and the registers
// (task L-7). Everything goes through the pads. Runs once in bypass mode (core on the 25 MHz
// reference clock) and once in PLL mode (1 GHz).
//
// Checks, against docs/spec/spec.md sections 3.0 and 3.1:
//   * the first response after reset is all zeros;
//   * ID reads "GEN0" and cannot be written;
//   * SCRATCH resets to 0 and reads back what was written;
//   * STATUS shows the lock and bypass straps, not busy, not done;
//   * unmapped addresses read 0 and ignore writes; both no-op codes answer with data 0;
//   * every response echoes the op and address of the previous command (checked by the
//     harness on every transaction) and the write data of a write;
//   * sclk cycles after the 44th are ignored and miso is 0 for them;
//   * the LFSR resets to 1, holds while lfsr_en = 0 and steps once per core cycle while it is 1;
//   * the same with the smallest gap between transactions the spec allows (16 core cycles
//     after the 44th rising sclk edge) and at a slower sclk.

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  pc_chip_harness h ();

  task automatic registers();
    logic [31:0] data;

    h.spi_expect(h.A_ID, h.ID_VALUE, "(ID)");
    h.spi_write(h.A_ID, 32'hDEAD_BEEF);
    h.spi_expect(h.A_ID, h.ID_VALUE, "(ID after a write)");

    for (int n = 0; n < 6; n++) begin
      case (n)
        0: data = 32'hFFFF_FFFF;
        1: data = 32'h0000_0000;
        2: data = 32'hA5A5_5A5A;
        3: data = 32'h8000_0001;
        default: data = $urandom();
      endcase
      h.spi_write(h.A_SCRATCH, data);
      h.spi_expect(h.A_SCRATCH, data, "(SCRATCH)");
    end

    // unmapped addresses: 0x107 .. 0x3FF
    h.spi_write(10'h107, 32'h1111_1111);
    h.spi_expect(10'h107, 32'h0, "(unmapped)");
    h.spi_write(10'h3FF, 32'h2222_2222);
    h.spi_expect(10'h3FF, 32'h0, "(unmapped)");
    h.spi_write(10'h200, 32'h3333_3333);
    h.spi_expect(10'h200, 32'h0, "(unmapped)");
    h.spi_expect(h.A_SCRATCH, data, "(SCRATCH after writes to other addresses)");

    // both no-op codes: echo, data 0, no effect (address and data chosen to look like a write)
    h.spi_cmd(h.OP_NOP, h.A_SCRATCH, 32'h4444_4444, data);
    h.spi_cmd(h.OP_NOP1, h.A_SCRATCH, 32'h5555_5555, data);
    h.spi_nop();
    h.spi_write(h.A_SCRATCH, 32'h0BAD_F00D);
    // extra sclk cycles after the 44th are ignored
    h.spi_cmd(h.OP_READ, h.A_SCRATCH, '0, data, 7);
    h.spi_cmd(h.OP_NOP, '0, '0, data, 20);
    `CHECK_EQ(data, 32'h0BAD_F00D);
    h.spi_expect(h.A_SCRATCH, 32'h0BAD_F00D, "(SCRATCH after long transactions)");
  endtask

  task automatic lfsr();
    logic [31:0] v0, v1;
    logic [63:0] s;
    realtime     t_on, t_off;
    int          expected_steps, steps;

    h.spi_expect(h.A_LFSR, 32'h1, "(LFSR reset value)");
    h.spi_expect(h.A_CTRL, 32'h0, "(CTRL reset value)");
    h.spi_write(h.A_CTRL, h.CTRL_LFSR_EN);
    t_on = h.t_edge44;
    h.spi_nop();
    h.spi_write(h.A_CTRL, 32'h0);
    t_off = h.t_edge44;
    h.spi_expect(h.A_CTRL, 32'h0, "(CTRL)");
    h.spi_read(h.A_LFSR, v0);
    h.spi_read(h.A_LFSR, v1);
    `CHECK_EQ(v1, v0);        // holds while disabled
    `CHECK_TRUE(v0 !== 32'h1); // and it did move

    // Both writes take the same time from their 44th sclk edge to the core, give or take the
    // synchronizer, so the LFSR ran for (t_off - t_on) core cycles +- a few.
    expected_steps = $rtoi((t_off - t_on) / h.core_period() + 0.5);
    s     = 64'h1;
    steps = -1;
    for (int n = 0; n <= expected_steps + 8; n++) begin
      if (n >= expected_steps - 8 && s[31:0] === v0) steps = n;
      s = h.lfsr_step(s);
    end
    $display("LFSR enabled for %0d core cycles (expected about %0d), value %h", steps, expected_steps, v0);
    `CHECK_TRUE(steps >= 0);

    // CTRL reads back lfsr_en and the heartbeat select; the start bits read 0 when idle.
    h.spi_write(h.A_CTRL, 32'hFFFF_FFF1);
    h.spi_expect(h.A_CTRL, 32'h0000_00F1, "(CTRL)");
    h.spi_write(h.A_CTRL, 32'h0);
    h.spi_expect(h.A_CTRL, 32'h0, "(CTRL)");
  endtask

  task automatic status(input bit bypass);
    logic [31:0] st;
    h.spi_read(h.A_STATUS, st);
    `CHECK_EQ(st, bypass ? 32'h2 : 32'h1);  // bypass: PLL powered down, no lock; not busy, not done
    `CHECK_EQ(h.pll_lock, !bypass);
  endtask

  task automatic run_mode(input bit bypass);
    logic [31:0] data;
    $display("---- %s mode", bypass ? "bypass" : "PLL");
    h.sclk_period = 40.0;
    h.t_gap       = 1000.0;
    h.power_up(bypass);

    // first transaction after reset: the harness expects an all-zero response
    h.spi_cmd(h.OP_READ, h.A_SCRATCH, '0, data);
    h.spi_cmd(h.OP_NOP, '0, '0, data);
    `CHECK_EQ(data, 32'h0);

    status(bypass);
    lfsr();
    registers();

    // the smallest gap the spec allows: 16 core cycles after the 44th rising edge
    h.t_gap = 16.0 * h.core_period();
    registers();

    // a slower SPI clock (5 MHz)
    h.sclk_period = 200.0;
    h.t_gap       = 1000.0;
    registers();
  endtask

  initial tb_watchdog(5ms);

  initial begin
    run_mode(1);
    run_mode(0);
    `CHECK_TRUE(h.n_xfers > 200);
    tb_finish();
  end

endmodule
