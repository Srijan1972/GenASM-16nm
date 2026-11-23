// verif/unit/async_fifo/tb_async_fifo.sv -- unit test of rtl/common/async_fifo.sv (M0 task
// L-6, "Done when" of S-4).
//
// Each case has independent write and read clocks: 1 GHz <-> 25 MHz in both directions at
// several phases, 1 GHz <-> about 100 MHz (the M1 stream clock) with a drifting phase, and two
// nearly equal clocks. The write side offers data and the read side takes it with
// probabilities that change during the test, including "writer only" and "reader only".
//
// Checked against a queue:
//   * no loss, no duplication, no reordering: every word taken equals the oldest word pushed;
//   * no overflow: the FIFO never holds more than DEPTH words (wput while wfull is ignored);
//   * no underflow: a word is only taken when one is stored (rget while rempty is ignored);
//   * full and empty are correct: wfull = 0 only when there is space and rempty = 0 only when
//     there is data (they may be late, never early); with the reader stopped the FIFO accepts
//     exactly DEPTH words and then reports full; with the writer stopped it empties and then
//     reports empty;
//   * the flags are not late by more than the synchronizer delay ("up to three cycles" in
//     async_fifo.sv): wfull = 1 with space available, or rempty = 1 with data stored, is only
//     seen within three cycles of the last pop, or push;
//   * reset values: not full, empty.

`include "genasm_tb_macros.svh"

module fifo_case #(
  parameter real WPERIOD = 1.0,   // ns
  parameter real RPERIOD = 40.0,  // ns
  parameter real PHASE   = 0.137, // ns, delay of the read clock's first edge
  parameter int  WIDTH   = 8,
  parameter int  DEPTH   = 8,
  parameter int  CYCLES  = 400    // length of each random phase, in cycles of the slower clock
) (
  output bit done
);
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  localparam real SLOW = (WPERIOD > RPERIOD) ? WPERIOD : RPERIOD;

  logic wclk = 1'b0, rclk = 1'b0;
  initial forever #(WPERIOD / 2.0) wclk = ~wclk;
  initial begin
    #(PHASE);
    forever #(RPERIOD / 2.0) rclk = ~rclk;
  end

  logic             wrst_n = 1'b0, rrst_n = 1'b0;
  logic             wput = 1'b0, rget = 1'b0;
  logic [WIDTH-1:0] wdata = '0;
  wire  [WIDTH-1:0] rdata;
  wire              wfull, rempty;

  async_fifo #(.WIDTH(WIDTH), .DEPTH(DEPTH)) dut (
    .wclk  (wclk),
    .wrst_n(wrst_n),
    .wput  (wput),
    .wdata (wdata),
    .wfull (wfull),
    .rclk  (rclk),
    .rrst_n(rrst_n),
    .rget  (rget),
    .rdata (rdata),
    .rempty(rempty)
  );

  // ---------------------------------------------------------------- drivers
  int unsigned put_pct = 0, get_pct = 0;  // chance per cycle, in percent

  // wdata counts every write-clock cycle, so consecutive words in the FIFO differ and a lost,
  // repeated or swapped word shows up as a data mismatch.
  always @(posedge wclk) begin
    wput  <= wrst_n && ($urandom_range(99) < put_pct);
    wdata <= wdata + 1'b1;
  end

  always @(posedge rclk) begin
    rget <= rrst_n && ($urandom_range(99) < get_pct);
  end

  // ---------------------------------------------------------------- scoreboard
  logic [WIDTH-1:0] model [$];
  int unsigned pushed = 0, popped = 0, put_ignored = 0, get_ignored = 0, max_fill = 0;
  realtime     t_pop = 0, t_push = 0;    // time of the last pop / push
  bit          full_seen = 0;

  always @(posedge wclk) begin
    if (wrst_n) begin
      `CHECK_TRUE(wfull === 1'b0 || wfull === 1'b1);
      if (wput === 1'b1) begin
        if (wfull === 1'b0) begin
          `CHECK_TRUE(model.size() < DEPTH);             // not full early: no overflow
          t_push = $realtime;
          model.push_back(wdata);
          pushed++;
          if (model.size() > max_fill) max_fill = model.size();
        end else begin
          put_ignored++;
        end
      end
      if (wfull === 1'b1) full_seen = 1;
      // wfull with space available: only because the last pop has not crossed yet
      if (wfull === 1'b1 && model.size() < DEPTH)
        `CHECK_TRUE($realtime - t_pop <= 3.0 * WPERIOD + 0.001);
    end
  end

  always @(posedge rclk) begin
    if (rrst_n) begin
      `CHECK_TRUE(rempty === 1'b0 || rempty === 1'b1);
      if (rempty === 1'b0) begin
        `CHECK_TRUE(model.size() > 0);                   // not "has data" early: no underflow
        if (model.size() > 0) `CHECK_EQ(rdata, model[0]); // the head is visible before the pop
      end
      if (rget === 1'b1) begin
        if (rempty === 1'b0 && model.size() > 0) begin
          t_pop = $realtime;
          void'(model.pop_front());
          popped++;
        end else begin
          get_ignored++;
        end
      end
      // rempty with data stored: only because the last push has not crossed yet
      if (rempty === 1'b1 && model.size() > 0)
        `CHECK_TRUE($realtime - t_push <= 3.0 * RPERIOD + 0.001);
    end
  end

  // ---------------------------------------------------------------- sequence
  task automatic run(int unsigned put, int unsigned get, int cycles);
    put_pct = put;
    get_pct = get;
    #(cycles * SLOW);
  endtask

  // Stops both sides and waits until the flags have settled.
  task automatic settle();
    put_pct = 0;
    get_pct = 0;
    #(8.0 * SLOW);
  endtask

  initial begin
    #(PHASE + 2.5 * SLOW + 0.013);
    `CHECK_EQ(wfull, 1'b0);
    `CHECK_EQ(rempty, 1'b1);
    wrst_n = 1'b1;
    rrst_n = 1'b1;
    #(2.0 * SLOW);

    repeat (3) begin
      // writer only: exactly DEPTH words go in, then full; more puts are ignored
      run(100, 0, 3 * DEPTH + 8);
      settle();
      `CHECK_EQ(model.size(), DEPTH);
      `CHECK_EQ(wfull, 1'b1);
      `CHECK_EQ(rempty, 1'b0);
      // reader only: everything comes out, then empty; more gets are ignored
      run(0, 100, 3 * DEPTH + 8);
      settle();
      `CHECK_EQ(model.size(), 0);
      `CHECK_EQ(rempty, 1'b1);
      `CHECK_EQ(wfull, 1'b0);

      run(100, 100, CYCLES);
      run(30, 100, CYCLES);
      run(100, 30, CYCLES);
      run(50, 50, CYCLES);
      run(5, 90, CYCLES);
      run(90, 5, CYCLES);
      // drain
      run(0, 100, 3 * DEPTH + 8);
      settle();
      `CHECK_EQ(model.size(), 0);
      `CHECK_EQ(rempty, 1'b1);
    end

    // Reset with words stored: empty and not full afterwards, and usable again.
    run(100, 0, DEPTH);
    settle();
    wrst_n = 1'b0;
    rrst_n = 1'b0;
    model.delete();
    #0.001;
    `CHECK_EQ(wfull, 1'b0);
    `CHECK_EQ(rempty, 1'b1);
    #(2.0 * SLOW);
    wrst_n = 1'b1;
    rrst_n = 1'b1;
    #(2.0 * SLOW);
    run(60, 60, CYCLES);
    run(0, 100, 3 * DEPTH + 8);
    settle();
    `CHECK_EQ(model.size(), 0);
    `CHECK_EQ(rempty, 1'b1);

    $display("%m: %0d words through, most stored %0d of %0d, %0d puts ignored (full), %0d gets ignored (empty)",
             popped, max_fill, DEPTH, put_ignored, get_ignored);
    `CHECK_TRUE(popped > 500);
    `CHECK_TRUE(max_fill == DEPTH && full_seen);
    `CHECK_TRUE(put_ignored > 0 && get_ignored > 0);
    done = 1;
  end

endmodule

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  bit [9:0] done;

  // 1 GHz -> 25 MHz and 25 MHz -> 1 GHz, three phases each
  fifo_case #(.WPERIOD(1.0),  .RPERIOD(40.0), .PHASE(0.137), .DEPTH(8))  u_f2s_a (.done(done[0]));
  fifo_case #(.WPERIOD(1.0),  .RPERIOD(40.0), .PHASE(0.500), .DEPTH(4))  u_f2s_b (.done(done[1]));
  fifo_case #(.WPERIOD(1.0),  .RPERIOD(40.0), .PHASE(0.873), .DEPTH(16)) u_f2s_c (.done(done[2]));
  fifo_case #(.WPERIOD(40.0), .RPERIOD(1.0),  .PHASE(0.137), .DEPTH(8))  u_s2f_a (.done(done[3]));
  fifo_case #(.WPERIOD(40.0), .RPERIOD(1.0),  .PHASE(0.500), .DEPTH(4))  u_s2f_b (.done(done[4]));
  fifo_case #(.WPERIOD(40.0), .RPERIOD(1.0),  .PHASE(0.873), .DEPTH(16)) u_s2f_c (.done(done[5]));
  // 1 GHz <-> ~100 MHz (M1 stream clock), drifting phase; 10-bit words as a second width
  fifo_case #(.WPERIOD(9.7),  .RPERIOD(1.0),  .PHASE(0.250), .WIDTH(10), .DEPTH(8), .CYCLES(1500)) u_m2f (.done(done[6]));
  fifo_case #(.WPERIOD(1.0),  .RPERIOD(9.7),  .PHASE(0.250), .WIDTH(10), .DEPTH(8), .CYCLES(1500)) u_f2m (.done(done[7]));
  // nearly equal clocks: every phase relation occurs
  fifo_case #(.WPERIOD(1.0),  .RPERIOD(1.03), .PHASE(0.400), .DEPTH(8), .CYCLES(5000)) u_near_a (.done(done[8]));
  fifo_case #(.WPERIOD(1.03), .RPERIOD(1.0),  .PHASE(0.400), .DEPTH(8), .CYCLES(5000)) u_near_b (.done(done[9]));

  initial tb_watchdog(50ms);

  initial begin
    wait (&done);
    tb_finish();
  end

endmodule
