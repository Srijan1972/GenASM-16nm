// verif/unit/stream_tx/tb_stream_tx.sv -- unit test of rtl/io/stream_tx.sv (task L1-3; "Done
// when" of S1-6), against docs/spec/spec.md section 4.3.
//
// Each case has an independent core clock and stream clock: 1 GHz and 25 MHz cores against a
// 100 MHz stream, a stream whose phase drifts against the core, and a 40 MHz stream.
//
// A model of dc_ctrl offers random result records (res_valid held until res_ready), a host
// model takes the bytes with random so_ready. Checked:
//   * every record comes out as exactly four bytes, MAGIC (8'h5A), TAG, STATUS, ED, in the
//     order offered: nothing lost, repeated or mixed across the clock crossing;
//   * so_valid and so_data hold while so_ready is 0 (the host may take as long as it likes);
//   * with the host not ready at all, the FIFO and the serializer fill, res_ready goes to 0
//     and stays there, and nothing is lost when the host comes back;
//   * busy is 1 while a record is being pushed and 0 when idle; reset values.

`include "genasm_tb_macros.svh"

module tx_case #(
  parameter real C_PERIOD  = 1.0,   // core clock, ns
  parameter real S_PERIOD  = 10.0,  // stream clock, ns
  parameter real PHASE     = 0.37,  // delay of the stream clock's first edge
  parameter int  N_RECORDS = 600
) (
  output bit done
);
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_pkg::*;
  import genasm_tb_pkg::*;

  logic clk = 1'b0, clk_s = 1'b0;
  initial forever #(C_PERIOD / 2.0) clk = ~clk;
  initial begin
    #(PHASE);
    forever #(S_PERIOD / 2.0) clk_s = ~clk_s;
  end

  logic        rst_n = 1'b0, rst_s_n = 1'b0;
  logic        res_valid = 1'b0;
  wire         res_ready;
  logic [7:0]  res_tag = '0, res_ed = '0;
  res_status_t res_status = RES_HIT;
  wire         busy;
  wire  [7:0]  so_data;
  wire         so_valid;
  logic        so_ready = 1'b0;

  stream_tx dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .res_valid (res_valid),
    .res_ready (res_ready),
    .res_tag   (res_tag),
    .res_status(res_status),
    .res_ed    (res_ed),
    .busy      (busy),
    .clk_s     (clk_s),
    .rst_s_n   (rst_s_n),
    .so_data   (so_data),
    .so_valid  (so_valid),
    .so_ready  (so_ready)
  );

  // ---------------------------------------------------------------- records offered (clk)
  logic [31:0] expected[$];       // {ED, STATUS byte, TAG, MAGIC}: byte 0 first out
  int unsigned res_gap_pct = 50;  // chance of idle cycles between records
  int unsigned n_offered = 0;

  task automatic offer(input int unsigned count);
    repeat (count) begin
      while ($urandom_range(99) < res_gap_pct) @(posedge clk);
      res_tag    <= 8'($urandom());
      res_status <= res_status_t'($urandom_range(3));
      res_ed     <= 8'($urandom());
      res_valid  <= 1'b1;
      do @(posedge clk); while (res_ready !== 1'b1);
      expected.push_back({res_ed, 6'b0, res_status, res_tag, 8'h5A});
      n_offered++;
      res_valid <= 1'b0;
    end
  endtask

  // ---------------------------------------------------------------- host (clk_s)
  int unsigned so_stall_pct = 30;
  bit          so_enable = 1;
  logic [7:0]  rec[$];
  int unsigned n_records = 0;
  logic        was_stalled = 1'b0;
  logic [7:0]  stalled_data;

  always @(posedge clk_s) begin
    if (rst_s_n) begin
      `CHECK_TRUE(so_valid === 1'b0 || so_valid === 1'b1);
      if (was_stalled) begin
        // a byte offered and not taken must still be there
        `CHECK_EQ(so_valid, 1'b1);
        `CHECK_EQ(so_data, stalled_data);
      end
      was_stalled = 1'b0;
      if (so_valid === 1'b1) begin
        if (so_ready) begin
          rec.push_back(so_data);
          if (rec.size() == 4) begin
            logic [31:0] want;
            check_count++;
            if (expected.size() == 0) begin
              tb_error($sformatf("%m: record %h %h %h %h, but none is expected", rec[0], rec[1], rec[2], rec[3]));
            end else begin
              want = expected.pop_front();
              if ({rec[3], rec[2], rec[1], rec[0]} !== want)
                tb_error($sformatf("%m: record %0d: %h %h %h %h, expected %h %h %h %h", n_records, rec[0], rec[1],
                                   rec[2], rec[3], want[7:0], want[15:8], want[23:16], want[31:24]));
            end
            n_records++;
            rec.delete();
          end
        end else begin
          was_stalled  = 1'b1;
          stalled_data = so_data;
        end
      end
      so_ready <= so_enable && ($urandom_range(99) >= so_stall_pct);
    end
  end

  task automatic drain();
    fork
      begin
        fork
          wait (expected.size() == 0);
          begin
            #(20_000.0 * S_PERIOD);
            tb_error($sformatf("%m: %0d records still expected", expected.size()));
            expected.delete();
          end
        join_any
        disable fork;
      end
    join
    repeat (12) @(posedge clk_s);
    repeat (12) @(posedge clk);
    `CHECK_EQ(rec.size(), 0);
    `CHECK_EQ(so_valid, 1'b0);
    `CHECK_EQ(busy, 1'b0);
    `CHECK_EQ(res_ready, 1'b1);
  endtask

  initial begin
    int unsigned records_before;

    #(PHASE + 3.3 * S_PERIOD + 0.013);
    `CHECK_EQ(so_valid, 1'b0);
    `CHECK_EQ(busy, 1'b0);
    rst_n   = 1'b1;
    rst_s_n = 1'b1;
    #(2.0 * S_PERIOD);
    `CHECK_EQ(res_ready, 1'b1);

    // random gaps and stalls; records back to back with a fast host; a slow host
    res_gap_pct = 50; so_stall_pct = 30; offer(N_RECORDS / 3); drain();
    res_gap_pct = 0;  so_stall_pct = 0;  offer(N_RECORDS / 3); drain();
    res_gap_pct = 0;  so_stall_pct = 90; offer(N_RECORDS / 3); drain();

    // The host takes nothing: the 8-byte FIFO, the output register and the serializer fill
    // (three records fit and a fourth is in the serializer), then res_ready stays 0.
    so_enable   = 0;
    res_gap_pct = 0;
    records_before      = n_records;
    fork
      offer(8);
    join_none
    #(60.0 * S_PERIOD + 60.0 * C_PERIOD);
    `CHECK_EQ(n_records, records_before);
    `CHECK_EQ(res_ready, 1'b0);
    `CHECK_EQ(busy, 1'b1);
    `CHECK_EQ(so_valid, 1'b1);
    `CHECK_TRUE(n_offered >= N_RECORDS / 3 * 3 + 3 && n_offered <= N_RECORDS / 3 * 3 + 4);
    so_enable    = 1;
    so_stall_pct = 20;
    wait fork;
    drain();
    `CHECK_EQ(n_records, records_before + 8);

    $display("%m: %0d records offered, %0d received", n_offered, n_records);
    `CHECK_EQ(n_records, n_offered);
    done = 1;
  end

endmodule

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  bit [4:0] done;

  tx_case #(.C_PERIOD(1.0),  .S_PERIOD(10.0), .PHASE(0.37)) u_pll_a  (.done(done[0]));
  tx_case #(.C_PERIOD(1.0),  .S_PERIOD(10.0), .PHASE(0.81)) u_pll_b  (.done(done[1]));
  tx_case #(.C_PERIOD(40.0), .S_PERIOD(10.0), .PHASE(3.70)) u_bypass (.done(done[2]));
  tx_case #(.C_PERIOD(1.0),  .S_PERIOD(10.3), .PHASE(0.25)) u_drift  (.done(done[3]));
  tx_case #(.C_PERIOD(1.0),  .S_PERIOD(25.0), .PHASE(0.61)) u_slow   (.done(done[4]));

  initial tb_watchdog(200ms);

  initial begin
    wait (&done);
    tb_finish();
  end

endmodule
