// verif/unit/stream_rx/tb_stream_rx.sv -- unit test of rtl/io/stream_rx.sv (task L1-3; "Done
// when" of S1-6), against docs/spec/spec.md section 4.
//
// Each case has an independent stream clock and core clock: 100 MHz against 1 GHz (the chip
// in PLL mode) at two phases, 100 MHz against 25 MHz (bypass mode, where the core is the
// slower side), a 97 MHz stream whose phase drifts against the 1 GHz core, and a 40 MHz stream.
//
// A host model sends random tasks as bytes with random idle cycles; a model of dc_ctrl takes
// the tokens with random stalls. The test builds, from the same random tasks, the token
// sequence the parser must produce, and compares every token taken:
//   * one TOK_HDR per header with TAG, MODE, K, M, N and hdr_bad;
//   * for a valid header, m TOK_PAT and n TOK_TXT tokens with the bases in sequence order
//     (4 per byte, the first in bits 1:0), tok_last on the last of each, and the unused bits
//     of the last byte ignored (they are random here);
//   * for a rejected header (m = 0, m > 64, n = 0, n > 16384, a reserved FLAGS bit) no payload
//     tokens: its ceil(m/4) + ceil(n/4) payload bytes are skipped, and the next header is found;
//   * bytes other than 8'hA5 between tasks are dropped and counted (ev_drop);
//   * ev_task and ev_reject once per header; a token holds its value while tok_ready is 0;
//   * with hold = 1 no new header is started, the 8-byte FIFO fills and si_ready goes to 0;
//   * nothing is lost or repeated across the clock crossing, whatever the stalls.

`include "genasm_tb_macros.svh"

module rx_case #(
  parameter real S_PERIOD = 10.0,  // stream clock, ns
  parameter real C_PERIOD = 1.0,   // core clock, ns
  parameter real PHASE    = 0.37,  // delay of the stream clock's first edge
  parameter int  N_TASKS  = 150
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
  logic [7:0]  si_data = '0;
  logic        si_valid = 1'b0;
  wire         si_ready;
  logic        hold = 1'b0;
  wire         tok_valid;
  logic        tok_ready = 1'b0;
  tok_kind_t   tok_kind;
  wire [1:0]   tok_base;
  wire         tok_last;
  wire [7:0]   hdr_tag, hdr_k;
  wire         hdr_mode, hdr_bad;
  wire [6:0]   hdr_m;
  wire [14:0]  hdr_n;
  wire         ev_drop, ev_task, ev_reject, busy;

  stream_rx dut (
    .clk_s    (clk_s),
    .rst_s_n  (rst_s_n),
    .si_data  (si_data),
    .si_valid (si_valid),
    .si_ready (si_ready),
    .clk      (clk),
    .rst_n    (rst_n),
    .hold     (hold),
    .tok_valid(tok_valid),
    .tok_ready(tok_ready),
    .tok_kind (tok_kind),
    .tok_base (tok_base),
    .tok_last (tok_last),
    .hdr_tag  (hdr_tag),
    .hdr_mode (hdr_mode),
    .hdr_k    (hdr_k),
    .hdr_m    (hdr_m),
    .hdr_n    (hdr_n),
    .hdr_bad  (hdr_bad),
    .ev_drop  (ev_drop),
    .ev_task  (ev_task),
    .ev_reject(ev_reject),
    .busy     (busy)
  );

  // ---------------------------------------------------------------- expected tokens
  typedef struct {
    tok_kind_t   kind;
    logic [1:0]  base;
    logic        last;
    logic [7:0]  tag, k;
    logic        mode, bad;
    logic [15:0] m, n;
  } tok_t;

  tok_t        expected[$];
  logic [7:0]  bytes[$];        // the host's byte stream
  int unsigned exp_tasks = 0, exp_rejects = 0, exp_drops = 0;

  // Appends one random task, valid or not, to the byte stream and to the expected tokens.
  function automatic void add_task();
    tok_t        t;
    logic [7:0]  flags;
    logic [15:0] m, n;
    bit          bad;
    logic [7:0]  b;

    m     = 16'($urandom_range(1, 64));
    n     = ($urandom_range(9) == 0) ? 16'($urandom_range(300, 2000)) : 16'($urandom_range(1, 130));
    flags = 8'($urandom_range(1));
    case ($urandom_range(11))                    // one header in four is rejected
      0: m = 16'd0;
      1: m = ($urandom_range(1) == 0) ? 16'd65 : 16'(256 + $urandom_range(1, 64));
      2: begin n = ($urandom_range(1) == 0) ? 16'd0 : 16'd16385; m = 16'($urandom_range(1, 8)); end
      3: flags = flags | 8'(2 << $urandom_range(6));
      default: ;
    endcase
    bad = (m == 0) || (m > 64) || (n == 0) || (n > 16384) || (flags[7:1] != 0);
    // keep a rejected header's payload short: n = 16385 would be 4097 bytes
    t.kind = TOK_HDR;
    t.base = 'x;
    t.last = 1'b0;
    t.tag  = 8'($urandom());
    t.k    = 8'($urandom());
    t.mode = flags[0];
    t.bad  = bad;
    t.m    = m;
    t.n    = n;
    expected.push_back(t);
    exp_tasks++;
    if (bad) exp_rejects++;

    bytes.push_back(8'hA5);
    bytes.push_back(t.tag);
    bytes.push_back(flags);
    bytes.push_back(t.k);
    bytes.push_back(m[7:0]);
    bytes.push_back(m[15:8]);
    bytes.push_back(n[7:0]);
    bytes.push_back(n[15:8]);
    if (bad) begin
      // payload the parser must skip: anything, MAGIC bytes included
      repeat ((int'(m) + 3) / 4 + (int'(n) + 3) / 4) bytes.push_back(($urandom_range(2) == 0) ? 8'hA5 : 8'($urandom()));
    end else begin
      for (int sect = 0; sect < 2; sect++) begin
        int unsigned len = (sect == 0) ? m : n;
        for (int unsigned x = 0; x < len; x += 4) begin
          b = 8'($urandom());                    // also the unused bits of the last byte
          bytes.push_back(b);
          for (int unsigned j = 0; j < 4 && x + j < len; j++) begin
            tok_t p;
            p.kind = (sect == 0) ? TOK_PAT : TOK_TXT;
            p.base = b[2*j +: 2];
            p.last = (x + j == len - 1);
            expected.push_back(p);
          end
        end
      end
    end
    // sometimes bytes that are not MAGIC before the next header
    if ($urandom_range(7) == 0) begin
      repeat ($urandom_range(1, 5)) begin
        do b = 8'($urandom()); while (b == 8'hA5);
        bytes.push_back(b);
        exp_drops++;
      end
    end
  endfunction

  // ---------------------------------------------------------------- host: bytes on clk_s
  int unsigned si_stall_pct = 30;
  int unsigned n_sent = 0;

  // Offers the bytes in order: a byte moves at an edge with si_valid and si_ready both 1.
  task automatic send_all();
    while (bytes.size() != 0) begin
      // idle cycles in front of some bytes
      while ($urandom_range(99) < si_stall_pct) @(posedge clk_s);
      si_data  <= bytes[0];
      si_valid <= 1'b1;
      do @(posedge clk_s); while (si_ready !== 1'b1);
      void'(bytes.pop_front());
      n_sent++;
      si_valid <= 1'b0;
      si_data  <= 8'($urandom());      // ignored while si_valid = 0
    end
  endtask

  // ---------------------------------------------------------------- dc_ctrl model: tokens on clk
  int unsigned tok_stall_pct = 30;
  int unsigned n_tokens = 0, n_ev_task = 0, n_ev_reject = 0, n_ev_drop = 0;
  logic        held = 1'b0;        // a token was offered and not taken
  tok_t        held_tok;

  function automatic tok_t sample();
    tok_t t;
    t.kind = tok_kind;
    t.base = tok_base;
    t.last = tok_last;
    t.tag  = hdr_tag;
    t.k    = hdr_k;
    t.mode = hdr_mode;
    t.bad  = hdr_bad;
    t.m    = 16'(hdr_m);
    t.n    = 16'(hdr_n);
    return t;
  endfunction

  function automatic bit same(tok_t a, tok_t b);
    if (a.kind != b.kind) return 0;
    if (a.kind == TOK_HDR) return a.tag === b.tag && a.k === b.k && a.mode === b.mode && a.bad === b.bad
                                  && (a.bad || (a.m[6:0] === b.m[6:0] && a.n[14:0] === b.n[14:0]));
    return a.base === b.base && a.last === b.last;
  endfunction

  always @(posedge clk) begin
    if (rst_n) begin
      if (ev_task === 1'b1)   n_ev_task++;
      if (ev_reject === 1'b1) n_ev_reject++;
      if (ev_drop === 1'b1)   n_ev_drop++;
      `CHECK_TRUE(tok_valid === 1'b0 || tok_valid === 1'b1);
      if (tok_valid === 1'b1) begin
        tok_t got;
        got = sample();
        // a token that was not taken must still be there, unchanged
        if (held) begin
          check_count++;
          if (!same(got, held_tok)) tb_error($sformatf("%m: a token changed while tok_ready was 0"));
        end
        if (tok_ready) begin
          tok_t want;
          n_tokens++;
          check_count++;
          if (expected.size() == 0) begin
            tb_error($sformatf("%m: token %0d (kind %0d), but none is expected", n_tokens, got.kind));
          end else begin
            want = expected.pop_front();
            if (!same(got, want))
              tb_error($sformatf("%m: token %0d: kind %0d base %0d last %b tag %h k %0d mode %b bad %b m %0d n %0d, expected kind %0d base %0d last %b tag %h k %0d mode %b bad %b m %0d n %0d",
                                 n_tokens, got.kind, got.base, got.last, got.tag, got.k, got.mode, got.bad, got.m, got.n,
                                 want.kind, want.base, want.last, want.tag, want.k, want.mode, want.bad, want.m, want.n));
          end
          held = 1'b0;
        end else begin
          held     = 1'b1;
          held_tok = got;
        end
      end else begin
        `CHECK_TRUE(!held);        // a token offered and not taken may not disappear
      end
      tok_ready <= ($urandom_range(99) >= tok_stall_pct);
    end
  end

  // ---------------------------------------------------------------- sequence
  task automatic drain();
    // every expected token taken, then quiet
    fork
      begin
        fork
          wait (expected.size() == 0);
          begin
            #(2000.0 * (S_PERIOD > C_PERIOD ? S_PERIOD : C_PERIOD) + 200_000.0);
            tb_error($sformatf("%m: %0d tokens still expected", expected.size()));
            expected.delete();
          end
        join_any
        disable fork;
      end
    join
    repeat (20) @(posedge clk);
    repeat (4) @(posedge clk_s);
  endtask

  initial begin
    int unsigned tasks_before;

    #(PHASE + 3.3 * S_PERIOD + 0.013);
    rst_n   = 1'b1;
    rst_s_n = 1'b1;
    #(2.0 * S_PERIOD);
    `CHECK_EQ(busy, 1'b0);
    `CHECK_EQ(tok_valid, 1'b0);

    // random tasks with stalls on both sides, then with none, then with a slow taker
    for (int phase = 0; phase < 3; phase++) begin
      si_stall_pct  = (phase == 1) ? 0 : 30;
      tok_stall_pct = (phase == 1) ? 0 : (phase == 2) ? 85 : 30;
      repeat (N_TASKS / 3) add_task();
      send_all();
      drain();
      `CHECK_EQ(n_ev_task, exp_tasks);
      `CHECK_EQ(n_ev_reject, exp_rejects);
      `CHECK_EQ(n_ev_drop, exp_drops);
      `CHECK_EQ(busy, 1'b0);
    end

    // hold: no new header is started; the FIFO fills and si_ready goes to 0
    si_stall_pct  = 0;
    tok_stall_pct = 0;
    hold          = 1'b1;
    tasks_before  = n_ev_task;
    repeat (3) add_task();
    fork
      send_all();
    join_none
    #(40.0 * S_PERIOD + 40.0 * C_PERIOD);
    `CHECK_EQ(n_ev_task, tasks_before);
    `CHECK_EQ(busy, 1'b0);
    `CHECK_EQ(si_ready, 1'b0);
    hold = 1'b0;
    wait fork;
    drain();
    `CHECK_EQ(n_ev_task, exp_tasks);
    `CHECK_EQ(n_ev_reject, exp_rejects);
    `CHECK_EQ(n_ev_drop, exp_drops);

    $display("%m: %0d bytes in, %0d tokens out, %0d headers (%0d rejected), %0d bytes dropped", n_sent, n_tokens,
             n_ev_task, n_ev_reject, n_ev_drop);
    `CHECK_TRUE(n_tokens > 5000 && n_ev_reject > 10 && n_ev_drop > 5);
    done = 1;
  end

endmodule

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  bit [4:0] done;

  rx_case #(.S_PERIOD(10.0), .C_PERIOD(1.0),  .PHASE(0.37)) u_pll_a  (.done(done[0]));
  rx_case #(.S_PERIOD(10.0), .C_PERIOD(1.0),  .PHASE(0.81)) u_pll_b  (.done(done[1]));
  rx_case #(.S_PERIOD(10.0), .C_PERIOD(40.0), .PHASE(3.70)) u_bypass (.done(done[2]));
  rx_case #(.S_PERIOD(10.3), .C_PERIOD(1.0),  .PHASE(0.25)) u_drift  (.done(done[3]));
  rx_case #(.S_PERIOD(25.0), .C_PERIOD(1.0),  .PHASE(0.61)) u_slow   (.done(done[4]));

  initial tb_watchdog(200ms);

  initial begin
    wait (&done);
    tb_finish();
  end

endmodule
