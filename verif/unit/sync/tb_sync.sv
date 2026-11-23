// verif/unit/sync/tb_sync.sv -- unit test of rtl/common/sync2.sv, reset_sync.sv and
// pulse_sync.sv (M0 task L-6, "Done when" of S-4).
//
// Every case below has two independent clocks, a source and a destination, with a phase offset
// that keeps their edges apart. The cases cover 1 GHz <-> 25 MHz in both directions at several
// phases (the chip's core and SPI/reference clocks) and 1 GHz <-> about 100 MHz with a period
// that makes the phase drift through the whole cycle (the M1 stream clock).
//
// RTL simulation has no metastability, so these are functional checks of the cells:
//   sync2       q is d as sampled two destination edges earlier, for 1 bit and for a bus;
//               asynchronous reset to 0.
//   reset_sync  the output falls with the input, with no clock edge needed, and rises on the
//               second destination edge after the input rises.
//   pulse_sync  one destination pulse per source event, each exactly one cycle wide, arriving
//               after the second destination edge that follows the event; src_tgl flips once
//               per event; a destination-only reset while src_tgl = 1 produces one event.
// What RTL simulation cannot show (resolution time, MTBF) is covered by the SDC rules for
// the *_sync_q1 flops and by the gate-level simulation.

`include "genasm_tb_macros.svh"

// One source/destination clock pair with all three cells.
module sync_case #(
  parameter real SRC_PERIOD = 1.0,   // ns
  parameter real DST_PERIOD = 40.0,  // ns
  parameter real PHASE      = 0.137, // ns, delay of the destination clock's first edge
  parameter int  N_EVENTS   = 300
) (
  output bit done
);
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  logic src_clk = 1'b0, dst_clk = 1'b0;
  initial forever #(SRC_PERIOD / 2.0) src_clk = ~src_clk;
  initial begin
    #(PHASE);
    forever #(DST_PERIOD / 2.0) dst_clk = ~dst_clk;
  end

  // A delay that ends away from every clock edge of this case is hard to guarantee for
  // arbitrary periods, so asynchronous inputs change a fixed 13 ps after a source falling edge
  // plus a random number of picoseconds; a change that lands exactly on a destination edge is
  // still deterministic in simulation because the checks below sample the same way the cells do.
  task automatic async_delay();
    repeat ($urandom_range(1, 4)) @(negedge src_clk);
    #(0.013 + 0.001 * $urandom_range(0, 200));
  endtask

  // ---------------------------------------------------------------- sync2
  logic       s2_rst_n = 1'b0;
  logic       s2_d1 = 1'b0;
  logic [3:0] s2_d4 = '0;
  wire        s2_q1;
  wire  [3:0] s2_q4;

  sync2 #(.WIDTH(1)) u_sync1 (.clk(dst_clk), .rst_n(s2_rst_n), .d(s2_d1), .q(s2_q1));
  sync2 #(.WIDTH(4)) u_sync4 (.clk(dst_clk), .rst_n(s2_rst_n), .d(s2_d4), .q(s2_q4));

  // The source side changes its outputs at src_clk edges, like flops in that domain. The bus
  // is a gray counter, the only kind of bus sync2 may carry.
  logic [3:0] gray_bin = '0;
  always @(posedge src_clk) begin
    if ($urandom_range(2) == 0) s2_d1 <= ~s2_d1;
    if ($urandom_range(3) == 0) begin
      gray_bin <= gray_bin + 1'b1;
      s2_d4    <= ((gray_bin + 4'd1) >> 1) ^ (gray_bin + 4'd1);
    end
  end

  // Reference: two sampling stages in the destination domain.
  logic       m1_a = 1'b0, m1_b = 1'b0;
  logic [3:0] m4_a = '0, m4_b = '0;
  int unsigned s2_samples = 0, s2_changes = 0;

  always @(posedge dst_clk or negedge s2_rst_n) begin
    if (!s2_rst_n) begin
      m1_a = 1'b0; m1_b = 1'b0;
      m4_a = '0;   m4_b = '0;
    end else begin
      `CHECK_EQ(s2_q1, m1_b);
      `CHECK_EQ(s2_q4, m4_b);
      if (m1_b !== m1_a) s2_changes++;
      m1_b = m1_a; m1_a = s2_d1;
      m4_b = m4_a; m4_a = s2_d4;
      s2_samples++;
    end
  end

  // ---------------------------------------------------------------- reset_sync
  logic rs_in = 1'b0;
  wire  rs_out;
  reset_sync u_reset_sync (.clk(dst_clk), .rst_n_in(rs_in), .rst_n_out(rs_out));

  task automatic test_reset_sync();
    repeat (20) begin
      // deassert: the output rises on the second destination edge, not before
      async_delay();
      rs_in = 1'b1;
      #0.001;
      `CHECK_EQ(rs_out, 1'b0);
      @(posedge dst_clk);
      #0.001;
      `CHECK_EQ(rs_out, 1'b0);
      @(negedge dst_clk);
      `CHECK_EQ(rs_out, 1'b0);
      @(posedge dst_clk);
      #0.001;
      `CHECK_EQ(rs_out, 1'b1);
      repeat ($urandom_range(0, 3)) @(posedge dst_clk);
      // assert: the output falls at once, without a clock edge
      async_delay();
      `CHECK_EQ(rs_out, 1'b1);
      rs_in = 1'b0;
      #0.001;
      `CHECK_EQ(rs_out, 1'b0);
      // a reset pulse shorter than a destination cycle still resets both stages
      async_delay();
      rs_in = 1'b1;
      @(posedge dst_clk);
      #0.002;
      rs_in = 1'b0;
      #0.001;
      `CHECK_EQ(rs_out, 1'b0);
      @(posedge dst_clk);
      #0.001;
      `CHECK_EQ(rs_out, 1'b0);
    end
  endtask

  // ---------------------------------------------------------------- pulse_sync
  logic ps_src_rst_n = 1'b0, ps_dst_rst_n = 1'b0;
  logic ps_pulse = 1'b0;
  wire  ps_tgl, ps_dst_pulse;

  pulse_sync u_pulse_sync (
    .src_clk  (src_clk),
    .src_rst_n(ps_src_rst_n),
    .src_pulse(ps_pulse),
    .src_tgl  (ps_tgl),
    .dst_clk  (dst_clk),
    .dst_rst_n(ps_dst_rst_n),
    .dst_pulse(ps_dst_pulse)
  );

  // Events must be at least three destination cycles apart (pulse_sync.sv); one source cycle
  // is added for the phase between the clocks.
  localparam int MIN_GAP = $rtoi($ceil(3.0 * DST_PERIOD / SRC_PERIOD)) + 1;

  int unsigned ps_sent = 0, ps_seen = 0, ps_tgl_flips = 0;
  realtime     ps_t_event = 0;   // time of the last source event
  bit          ps_expect = 0;    // an event is on its way
  bit          ps_timed = 0;     // ... and its latency is checked
  logic        ps_prev = 1'b0;   // dst_pulse at the previous destination edge

  always @(ps_tgl) if (ps_src_rst_n) ps_tgl_flips++;

  always @(posedge dst_clk) begin
    if (ps_dst_rst_n) begin
      if (ps_dst_pulse === 1'b1) begin
        ps_seen++;
        `CHECK_TRUE(ps_prev === 1'b0);   // one cycle wide
        `CHECK_TRUE(ps_expect);          // not a spurious pulse
        ps_expect = 0;
      end
      `CHECK_TRUE(ps_dst_pulse === 1'b0 || ps_dst_pulse === 1'b1);
      ps_prev = ps_dst_pulse;
    end else begin
      ps_prev = 1'b0;
    end
  end

  // The pulse starts at the second destination edge after the event.
  always @(posedge ps_dst_pulse) begin
    if (ps_dst_rst_n && ps_expect && ps_timed) begin
      realtime delay;
      delay = $realtime - ps_t_event;
      `CHECK_TRUE(delay > DST_PERIOD && delay <= 2.0 * DST_PERIOD + 0.001);
    end
  end

  task automatic send_event();
    @(posedge src_clk);
    ps_pulse <= 1'b1;
    @(posedge src_clk);
    ps_pulse   <= 1'b0;
    ps_t_event  = $realtime;
    ps_expect   = 1;
    ps_timed    = 1;
    ps_sent++;
  endtask

  task automatic test_pulse_sync();
    int unsigned seen_before;

    // back-to-back events at the minimum spacing, then random spacing
    for (int e = 0; e < N_EVENTS; e++) begin
      send_event();
      repeat (MIN_GAP - 1 + (e < N_EVENTS / 2 ? 0 : $urandom_range(0, 2 * MIN_GAP))) @(posedge src_clk);
    end
    repeat (MIN_GAP) @(posedge src_clk);
    `CHECK_EQ(ps_seen, ps_sent);
    `CHECK_EQ(ps_tgl_flips, ps_sent);

    // Destination-only reset while src_tgl = 1: one event when the destination leaves reset
    // (pulse_sync.sv, last rule; spec section 6.2 "core-only reset").
    if (ps_tgl !== 1'b1) begin
      send_event();
      repeat (MIN_GAP) @(posedge src_clk);
    end
    `CHECK_EQ(ps_tgl, 1'b1);
    seen_before = ps_seen;
    async_delay();
    ps_dst_rst_n = 1'b0;
    repeat (2) @(posedge dst_clk);
    #0.001;
    `CHECK_EQ(ps_dst_pulse, 1'b0);
    async_delay();
    ps_expect    = 1;       // the replayed event
    ps_timed     = 0;       // it starts at the reset release, not at a source event
    ps_dst_rst_n = 1'b1;
    repeat (5) @(posedge dst_clk);
    `CHECK_EQ(ps_seen, seen_before + 1);

    // and with src_tgl = 0 the destination reset produces nothing
    send_event();
    repeat (MIN_GAP) @(posedge src_clk);
    `CHECK_EQ(ps_tgl, 1'b0);
    seen_before = ps_seen;
    async_delay();
    ps_dst_rst_n = 1'b0;
    repeat (2) @(posedge dst_clk);
    async_delay();
    ps_dst_rst_n = 1'b1;
    repeat (5) @(posedge dst_clk);
    `CHECK_EQ(ps_seen, seen_before);
    `CHECK_TRUE(!ps_expect);
  endtask

  // ---------------------------------------------------------------- sequence
  initial begin
    // reset values
    #(PHASE + 2.0 * DST_PERIOD + 0.013);
    `CHECK_EQ(s2_q1, 1'b0);
    `CHECK_EQ(s2_q4, 4'h0);
    `CHECK_EQ(rs_out, 1'b0);
    `CHECK_EQ(ps_tgl, 1'b0);
    `CHECK_EQ(ps_dst_pulse, 1'b0);
    s2_rst_n     = 1'b1;
    ps_src_rst_n = 1'b1;
    ps_dst_rst_n = 1'b1;

    fork
      test_reset_sync();
      test_pulse_sync();
    join

    // sync2: asynchronous reset in the middle of traffic
    async_delay();
    s2_rst_n = 1'b0;
    #0.001;
    `CHECK_EQ(s2_q1, 1'b0);
    `CHECK_EQ(s2_q4, 4'h0);
    async_delay();
    s2_rst_n = 1'b1;
    repeat (50) @(posedge dst_clk);

    `CHECK_TRUE(s2_samples > 500 && s2_changes > 50);
    done = 1;
  end

endmodule

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  bit [9:0] done;

  // 1 GHz -> 25 MHz and 25 MHz -> 1 GHz (core <-> SPI / reference clock), three phases each
  sync_case #(.SRC_PERIOD(1.0),  .DST_PERIOD(40.0), .PHASE(0.137))  u_f2s_a (.done(done[0]));
  sync_case #(.SRC_PERIOD(1.0),  .DST_PERIOD(40.0), .PHASE(0.500))  u_f2s_b (.done(done[1]));
  sync_case #(.SRC_PERIOD(1.0),  .DST_PERIOD(40.0), .PHASE(0.873))  u_f2s_c (.done(done[2]));
  sync_case #(.SRC_PERIOD(40.0), .DST_PERIOD(1.0),  .PHASE(0.137))  u_s2f_a (.done(done[3]));
  sync_case #(.SRC_PERIOD(40.0), .DST_PERIOD(1.0),  .PHASE(0.500))  u_s2f_b (.done(done[4]));
  sync_case #(.SRC_PERIOD(40.0), .DST_PERIOD(1.0),  .PHASE(0.873))  u_s2f_c (.done(done[5]));
  // 1 GHz <-> ~100 MHz (M1 stream clock); 9.7 ns makes the phase drift over the whole cycle
  sync_case #(.SRC_PERIOD(1.0),  .DST_PERIOD(9.7),  .PHASE(0.250))  u_f2m   (.done(done[6]));
  sync_case #(.SRC_PERIOD(9.7),  .DST_PERIOD(1.0),  .PHASE(0.250))  u_m2f   (.done(done[7]));
  // nearly equal clocks: every phase relation occurs
  sync_case #(.SRC_PERIOD(1.0),  .DST_PERIOD(1.03), .PHASE(0.400))  u_near_a (.done(done[8]));
  sync_case #(.SRC_PERIOD(1.03), .DST_PERIOD(1.0),  .PHASE(0.400))  u_near_b (.done(done[9]));

  initial tb_watchdog(20ms);

  initial begin
    wait (&done);
    tb_finish();
  end

endmodule
