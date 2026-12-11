// verif/chip/m1_stream/tb_m1_stream.sv -- M1 chip test: the two byte streams (task L1-4),
// against docs/spec/spec.md section 4. Runs once in bypass mode and once in PLL mode. Every
// result of a valid task is the C model's; the counters are read over SPI.
//
//   1. Rejected headers (4.4): m = 0, m > 64, n = 0, n > 16384, a reserved FLAGS bit, with
//      16-bit lengths up to 65535 (also ones whose low bits alone would be valid). The chip must read and drop exactly ceil(m/4) + ceil(n/4)
//      payload bytes (random here, 8'hA5 included) and answer REJECT with the header's tag, in
//      order, between valid tasks. REJECTS and TASKS_IN count them.
//   2. Lost framing (4.4): bytes that are not 8'hA5 where a header must start are dropped and
//      counted in SYNC_DROPS, and the next task is taken normally.
//   3. Payload that looks like MAGIC: tasks whose pattern and text bytes are all 8'hA5.
//   4. Output backpressure (4.1): with so_ready held at 0 the chip stops taking input once its
//      FIFOs and both task slots are full (si_ready = 0), nothing is lost, and all results
//      come out in order when the host is ready again.
//   5. CTRL.hold (3.2): no new task is started (the input FIFO fills, si_ready = 0, TASKS_IN
//      does not move, STATUS stays idle); a task already started is finished; clearing hold
//      lets the waiting tasks through.
//   6. Tasks of very different lengths (1 to 16384 text bases) back to back, in random order,
//      with random stalls on both streams and tags that are not consecutive.
//   7. Slower stream clocks (40 and 77 MHz instead of 100 MHz).

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  genasm_chip_harness h ();

  genasm_case cases[$];        // every case
  genasm_case short_cases[$];  // n <= 200

  // What the counters must read (since the last reset).
  int unsigned exp_tasks = 0, exp_rejects = 0, exp_drops = 0;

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

  task automatic send_short();
    h.run_case(short_cases[$urandom_range(short_cases.size() - 1)], 8'($urandom()));
    exp_tasks++;
  endtask

  task automatic check_counters(input string what);
    h.spi_expect(h.A_TASKS_IN, exp_tasks, {"(TASKS_IN ", what, ")"});
    h.spi_expect(h.A_TASKS_OUT, exp_tasks, {"(TASKS_OUT ", what, ")"});
    h.spi_expect(h.A_REJECTS, exp_rejects, {"(REJECTS ", what, ")"});
    h.spi_expect(h.A_SYNC_DROPS, exp_drops, {"(SYNC_DROPS ", what, ")"});
    h.spi_expect(h.A_STATUS, h.idle_status(), {"(STATUS ", what, ")"});
  endtask

  // ---------------------------------------------------------------- 1. rejected headers
  task automatic send_bad_header(input logic [7:0] flags, input logic [15:0] m, input logic [15:0] n);
    logic [7:0] bytes[$], payload[$];
    logic [7:0] tag;
    tag = 8'($urandom());
    repeat (h.payload_size(m, n)) payload.push_back(($urandom_range(3) == 0) ? 8'hA5 : 8'($urandom()));
    h.raw_task_bytes(bytes, tag, flags, 8'($urandom()), m, n, payload);
    h.expect_result(tag, h.RES_REJECT, 8'hFF, $sformatf("rejected header flags=%h m=%0d n=%0d", flags, m, n));
    h.send_bytes(bytes);
    exp_tasks++;
    exp_rejects++;
  endtask

  task automatic rejects();
    send_short();
    send_bad_header(8'h00, 16'd0, 16'd20);       // m = 0
    send_short();
    send_bad_header(8'h00, 16'd65, 16'd20);      // m = PAT_MAX + 1
    send_bad_header(8'h01, 16'd64, 16'd0);       // n = 0
    send_short();
    send_bad_header(8'h00, 16'd64, 16'd16385);   // n = TEXT_MAX + 1
    send_bad_header(8'h02, 16'd20, 16'd20);      // reserved FLAGS bit 1
    send_bad_header(8'h81, 16'd20, 16'd20);      // reserved FLAGS bit 7
    send_short();
    send_bad_header(8'h00, 16'd0, 16'd0);        // no payload at all
    send_bad_header(8'h00, 16'd0, 16'd0);
    send_short();
    send_bad_header(8'h00, 16'd300, 16'd40000);  // lengths far outside: 10075 bytes to skip
    send_bad_header(8'h00, 16'h0120, 16'd20);    // m = 288: its low byte alone (32) would be valid
    send_bad_header(8'h00, 16'd20, 16'h8005);    // n = 32773: its low 15 bits alone (5) would be valid
    send_bad_header(8'h00, 16'hFFFF, 16'd1);
    send_bad_header(8'h00, 16'd1, 16'hFFFF);
    send_short();
    send_short();
    h.wait_results();
    check_counters("after the rejected headers");
  endtask

  // ---------------------------------------------------------------- 2. lost framing
  task automatic lost_framing();
    logic [7:0] junk[$];
    int unsigned n;
    for (int round = 0; round < 4; round++) begin
      junk.delete();
      n = (round == 0) ? 1 : $urandom_range(2, 40);
      repeat (n) begin
        logic [7:0] b;
        do b = 8'($urandom()); while (b == 8'hA5);
        junk.push_back(b);
      end
      h.send_bytes(junk);
      exp_drops += n;
      send_short();
      send_short();
      h.wait_results();
    end
    check_counters("after bytes outside a task");
  endtask

  // ---------------------------------------------------------------- 3. payload of MAGIC bytes
  task automatic magic_payload();
    int unsigned found = 0;
    foreach (cases[x]) begin
      if (cases[x].name == "a5_exact" || cases[x].name == "a5_sub") begin
        send_short();
        h.run_case(cases[x]);
        exp_tasks++;
        found++;
      end
    end
    `CHECK_TRUE(found >= 3);
    h.wait_results();
    check_counters("after payloads of MAGIC bytes");
  endtask

  // ---------------------------------------------------------------- 4. output backpressure
  task automatic backpressure(input bit bypass);
    int unsigned results_before;
    logic [31:0] st, out_cnt;

    results_before = h.n_results;
    h.so_enable = 0;
    fork
      repeat (14) send_short();
    join_none
    // long enough for every task the chip can hold to be loaded and run
    #(bypass ? 400_000.0 : 60_000.0);
    `CHECK_EQ(h.n_results, results_before);     // the host took nothing
    `CHECK_EQ(h.si_ready, 1'b0);                // the chip takes no more input
    `CHECK_TRUE(h.si_valid === 1'b1);           // and the host still has bytes to send
    h.spi_read(h.A_STATUS, st);
    `CHECK_EQ(st[h.ST_IDLE], 1'b0);
    `CHECK_EQ(st[h.ST_SLOT0] & st[h.ST_SLOT1], 1'b1);  // both task slots hold a task
    `CHECK_EQ(st[h.ST_DC_BUSY], 1'b1);                 // a result is waiting
    h.spi_read(h.A_TASKS_OUT, out_cnt);
    #20_000.0;
    h.spi_expect(h.A_TASKS_OUT, out_cnt, "(TASKS_OUT while the output is blocked)");
    `CHECK_EQ(h.n_results, results_before);

    h.so_enable = 1;
    wait fork;
    h.wait_results();
    `CHECK_EQ(h.n_results, results_before + 14);
    check_counters("after output backpressure");
  endtask

  // ---------------------------------------------------------------- 5. CTRL.hold
  task automatic hold(input bit bypass);
    int unsigned results_before, tasks_before;
    genasm_case  long_case;

    // hold while idle: nothing starts
    results_before = h.n_results;
    tasks_before   = exp_tasks;
    h.spi_write(h.A_CTRL, h.CTRL_HOLD);
    fork
      repeat (3) send_short();
    join_none
    #50_000.0;
    `CHECK_EQ(h.n_results, results_before);
    `CHECK_EQ(h.si_ready, 1'b0);                         // the 8-byte input FIFO is full
    h.spi_expect(h.A_CTRL, h.CTRL_HOLD, "(CTRL.hold)");
    h.spi_expect(h.A_TASKS_IN, tasks_before, "(TASKS_IN while held)");
    h.spi_expect(h.A_STATUS, h.idle_status(), "(STATUS while held: no task started)");
    h.spi_write(h.A_CTRL, 32'h0);
    wait fork;
    h.wait_results();
    `CHECK_EQ(h.n_results, results_before + 3);

    // hold set while a task is being loaded: that task is finished, the next one waits
    foreach (cases[x]) if (cases[x].name == "long_n4097") long_case = cases[x];
    `CHECK_TRUE(long_case != null);
    if (long_case == null) return;
    results_before = h.n_results;
    tasks_before   = exp_tasks;
    fork
      begin
        h.run_case(long_case);
        exp_tasks++;
        send_short();
      end
    join_none
    #3_000.0;                                            // about 300 of its 1045 bytes sent
    h.spi_write(h.A_CTRL, h.CTRL_HOLD);
    #(bypass ? 400_000.0 : 100_000.0);
    `CHECK_EQ(h.n_results, results_before + 1);          // the long task's result, not the next
    h.spi_expect(h.A_TASKS_IN, tasks_before + 1, "(TASKS_IN: the task after the held one has not started)");
    h.spi_expect(h.A_TASKS_OUT, tasks_before + 1, "(TASKS_OUT: the held task was finished)");
    h.spi_write(h.A_CTRL, 32'h0);
    wait fork;
    h.wait_results();
    `CHECK_EQ(h.n_results, results_before + 2);
    check_counters("after CTRL.hold");
  endtask

  // ---------------------------------------------------------------- 6. mixed lengths
  task automatic mixed_lengths();
    int unsigned order[];
    order = new[cases.size()];
    foreach (order[x]) order[x] = x;
    order.shuffle();
    h.next_tag     = 8'($urandom());
    h.tag_step     = 8'd37;
    h.si_stall_pct = 40;
    h.so_stall_pct = 40;
    foreach (order[x]) begin
      h.run_case(cases[order[x]], 8'($urandom()));
      exp_tasks++;
    end
    h.wait_results();
    h.si_stall_pct = 0;
    h.so_stall_pct = 0;
    h.tag_step     = 8'd1;
    check_counters("after tasks of mixed lengths");
  endtask

  // ---------------------------------------------------------------- 7. stream clock rates
  task automatic stream_rates();
    real periods[2] = '{25.0, 13.0};
    foreach (periods[p]) begin
      repeat (4) @(posedge h.stream_clk);
      h.stream_period = periods[p];
      repeat (4) @(posedge h.stream_clk);
      h.so_stall_pct = 20;
      repeat (30) send_short();
      h.wait_results();
      h.so_stall_pct = 0;
    end
    repeat (4) @(posedge h.stream_clk);
    h.stream_period = 10.0;
    repeat (4) @(posedge h.stream_clk);
    check_counters("after slower stream clocks");
  endtask

  task automatic run_mode(input bit bypass);
    $display("---- %s mode", bypass ? "bypass" : "PLL");
    h.power_up(bypass);
    exp_tasks   = 0;
    exp_rejects = 0;
    exp_drops   = 0;
    rejects();
    lost_framing();
    magic_payload();
    backpressure(bypass);
    hold(bypass);
    mixed_lengths();
    stream_rates();
    $display("%0d task headers, %0d rejected, %0d bytes dropped", exp_tasks, exp_rejects, exp_drops);
  endtask

  initial tb_watchdog(400ms);

  initial begin
    load_set("vectors_filter");
    load_set("vectors_window");
    $display("%0d cases, %0d with short texts", cases.size(), short_cases.size());
    `CHECK_TRUE(cases.size() >= 150 && short_cases.size() >= 100);

    run_mode(1);
    run_mode(0);

    $display("%0d result records: %0d hits, %0d misses, %0d rejects", h.n_results, h.n_hits, h.n_misses, h.n_rejects);
    `CHECK_TRUE(h.n_rejects == 26);
    tb_finish();
  end

endmodule
