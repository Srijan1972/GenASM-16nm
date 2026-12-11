// verif/common/genasm_chip_harness.sv -- the M1 chip (genasm_top) with a host model, driven
// and observed through its pads only, so that the same tests run on RTL and on the routed
// netlist. Clock, reset, PLL and SPI are the M0 host (chip_host.svh); this file adds the two
// byte streams of spec sections 2.2 and 4 and the M1 register map (spec 3.2).
//
// A test instantiates it as `h`:
//
//   genasm_chip_harness h ();
//   initial begin
//     h.power_up(.bypass(1));
//     h.run_case(c);                 // send one golden-model case, expect the model's result
//     h.wait_results();              // every expected result record has arrived, in order
//     h.spi_expect(h.A_TASKS_OUT, 1);
//   end
//
// Input stream (host -> chip). send_bytes() drives si_data/si_valid 1 ns after a rising
// stream_clk edge (spec 2.2: 0.5 to 3.0 ns) and holds each byte until an edge at which si_ready
// is 1. si_stall_pct is the chance, per byte, of idle cycles in front of it.
// Output stream (chip -> host). A byte moves at an edge with so_valid and so_ready both 1;
// so_ready is redrawn every cycle and is 0 with probability so_stall_pct. Bytes are grouped
// into 4-byte result records and compared with the queue of expected records: MAGIC, TAG,
// STATUS and ED, in the order the tasks were sent (spec 4.3).
//
// PLL mode needs  -defparam tb.h.dut.u_clk_rst_gen.u_pll.PseudoMode=1  (the test's xrun.args).

`include "genasm_tb_macros.svh"

module genasm_chip_harness;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  // ---------------------------------------------------------------- register map (spec 3.2)
  localparam logic [9:0] A_ID          = 10'h100;
  localparam logic [9:0] A_SCRATCH     = 10'h101;
  localparam logic [9:0] A_CONFIG      = 10'h102;
  localparam logic [9:0] A_STATUS      = 10'h103;
  localparam logic [9:0] A_CTRL        = 10'h104;
  localparam logic [9:0] A_TASKS_IN    = 10'h105;
  localparam logic [9:0] A_TASKS_OUT   = 10'h106;
  localparam logic [9:0] A_SYNC_DROPS  = 10'h107;
  localparam logic [9:0] A_REJECTS     = 10'h108;
  localparam logic [9:0] A_LAST_RESULT = 10'h109;
  localparam logic [9:0] A_LAST_CYCLES = 10'h10A;
  localparam logic [9:0] A_DC_CYCLES   = 10'h10B;

  localparam logic [31:0] ID_VALUE     = 32'h4745_4E31;  // "GEN1"
  localparam logic [31:0] CONFIG_VALUE = 32'h4040_4000;  // NUM_PE 64, PAT_MAX 64, TEXT_MAX 16384

  // STATUS bits and CTRL fields
  localparam int ST_LOCK = 0, ST_BYPASS = 1, ST_RX_BUSY = 2, ST_DC_BUSY = 3, ST_TX_BUSY = 4,
                 ST_SLOT0 = 5, ST_SLOT1 = 6, ST_IDLE = 7;
  localparam logic [31:0] CTRL_HOLD = 32'h1, CTRL_CLEAR = 32'h2;

  // Stream format (spec 4)
  localparam logic [7:0] IN_MAGIC  = 8'hA5;
  localparam logic [7:0] OUT_MAGIC = 8'h5A;
  localparam bit         MODE_FILTER = 1'b0, MODE_WINDOW = 1'b1;
  localparam logic [1:0] RES_HIT = 2'd0, RES_MISS = 2'd1, RES_REJECT = 2'd2, RES_LIMIT = 2'd3;
  localparam int         PAT_MAX = 64, TEXT_MAX = 16384;

  localparam real T_DRIVE = 1.0;  // ns after a rising stream_clk edge at which the host drives

  `include "chip_host.svh"

  // ---------------------------------------------------------------- stream pins
  real        stream_period = 10.0;  // ns; spec 2.2: <= 100 MHz
  logic       stream_clk = 1'b0;
  logic [7:0] si_data    = '0;
  logic       si_valid   = 1'b0;
  wire        si_ready;
  wire  [7:0] so_data;
  wire        so_valid;
  logic       so_ready   = 1'b0;

  // An odd offset keeps stream_clk edges away from the reference and SPI clock edges.
  initial begin
    #3.7;
    forever #(stream_period / 2.0) stream_clk = ~stream_clk;
  end

  genasm_top dut (
    .ref_clk   (ref_clk),
    .rst_n     (rst_n),
    .pll_bypass(pll_bypass),
    .pll_pd    (pll_pd),
    .spi_sclk  (spi_sclk),
    .spi_cs_n  (spi_cs_n),
    .spi_mosi  (spi_mosi),
    .spi_miso  (spi_miso),
    .pll_lock  (pll_lock),
    .heartbeat (heartbeat),
    .stream_clk(stream_clk),
    .si_data   (si_data),
    .si_valid  (si_valid),
    .si_ready  (si_ready),
    .so_data   (so_data),
    .so_valid  (so_valid),
    .so_ready  (so_ready)
  );

  // STATUS when nothing is in the chip, with the strap bits of the current mode.
  function automatic logic [31:0] idle_status();
    return {24'h0, 1'b1, 5'b0, pll_bypass, !pll_bypass};
  endfunction

  // ---------------------------------------------------------------- input stream driver
  int unsigned si_stall_pct = 0;   // chance per byte of idle cycles before it
  int unsigned n_bytes_sent = 0;

  // Sends the bytes in order. Returns one T_DRIVE after the edge that took the last byte, with
  // si_valid = 0.
  task automatic send_bytes(input logic [7:0] bytes[$]);
    @(posedge stream_clk);
    #(T_DRIVE);
    foreach (bytes[x]) begin
      if ($urandom_range(99) < si_stall_pct) begin
        si_valid = 1'b0;
        si_data  = 8'($urandom());        // must be ignored while si_valid = 0
        repeat ($urandom_range(1, 6)) @(posedge stream_clk);
        #(T_DRIVE);
      end
      si_data  = bytes[x];
      si_valid = 1'b1;
      do @(posedge stream_clk); while (si_ready !== 1'b1);
      n_bytes_sent++;
      #(T_DRIVE);
    end
    si_valid = 1'b0;
    si_data  = '0;
  endtask

  // Appends a base sequence, 4 bases per byte, the first in bits 1:0 (spec 4.2). The unused
  // bits of the last byte get `fill` (the chip must ignore them).
  function automatic void pack_bases(ref logic [7:0] bytes[$], input logic [1:0] seq[], input logic [7:0] fill = 8'h00);
    logic [7:0] b;
    for (int unsigned x = 0; x < seq.size(); x += 4) begin
      b = fill;
      for (int unsigned j = 0; j < 4 && x + j < seq.size(); j++) b[2*j +: 2] = seq[x + j];
      bytes.push_back(b);
    end
  endfunction

  // The bytes of one task (spec 4.2). m and n default to the sequence lengths.
  function automatic void task_bytes(ref logic [7:0] bytes[$], input logic [7:0] tag, input bit mode,
                                     input int unsigned k, input logic [1:0] pattern[], input logic [1:0] text[],
                                     input logic [7:0] fill = 8'h00);
    bytes.push_back(IN_MAGIC);
    bytes.push_back(tag);
    bytes.push_back({7'b0, mode});
    bytes.push_back(8'(k));
    bytes.push_back(8'(pattern.size()));
    bytes.push_back(8'(pattern.size() >> 8));
    bytes.push_back(8'(text.size()));
    bytes.push_back(8'(text.size() >> 8));
    pack_bases(bytes, pattern, fill);
    pack_bases(bytes, text, fill);
  endfunction

  // A header with any field values and `payload` bytes after it, for the error cases of
  // spec 4.4 (run_case() builds valid tasks). m and n are the 16-bit header fields.
  function automatic void raw_task_bytes(ref logic [7:0] bytes[$], input logic [7:0] tag, input logic [7:0] flags,
                                         input logic [7:0] k, input logic [15:0] m, input logic [15:0] n,
                                         input logic [7:0] payload[$]);
    bytes.push_back(IN_MAGIC);
    bytes.push_back(tag);
    bytes.push_back(flags);
    bytes.push_back(k);
    bytes.push_back(m[7:0]);
    bytes.push_back(m[15:8]);
    bytes.push_back(n[7:0]);
    bytes.push_back(n[15:8]);
    foreach (payload[x]) bytes.push_back(payload[x]);
  endfunction

  // Payload bytes the chip reads for a header with these lengths: ceil(m/4) + ceil(n/4).
  function automatic int unsigned payload_size(input logic [15:0] m, input logic [15:0] n);
    return (int'(m) + 3) / 4 + (int'(n) + 3) / 4;
  endfunction

  // ---------------------------------------------------------------- expected results
  typedef struct {
    logic [7:0] tag;
    logic [1:0] status;
    logic [7:0] ed;
    string      name;
  } result_t;

  result_t     expected[$];
  logic [7:0]  next_tag     = 8'h00;  // tag of the next task run_case() sends
  logic [7:0]  tag_step     = 8'd1;   // added to it after every task
  int unsigned n_results    = 0;      // result records received
  int unsigned n_hits       = 0, n_misses = 0, n_rejects = 0;
  result_t     last_result;           // the last record received (as received)

  function automatic void expect_result(input logic [7:0] tag, input logic [1:0] status, input logic [7:0] ed,
                                        input string name = "");
    result_t r;
    r.tag    = tag;
    r.status = status;
    r.ed     = ed;
    r.name   = name;
    expected.push_back(r);
  endfunction

  // ---------------------------------------------------------------- output stream monitor
  int unsigned so_stall_pct = 0;      // chance per cycle that the host is not ready
  bit          so_enable    = 1;      // 0 = the host takes nothing
  logic [7:0]  rec[$];                // bytes of the record being received

  always @(posedge stream_clk) begin
    if (so_valid === 1'b1 && so_ready === 1'b1) begin
      `CHECK_TRUE(!$isunknown(so_data));
      rec.push_back(so_data);
      if (rec.size() == 4) begin
        check_record();
        rec.delete();
      end
    end
    so_ready <= #(T_DRIVE) (so_enable && $urandom_range(99) >= so_stall_pct);
  end

  function automatic void check_record();
    result_t want;
    last_result.tag    = rec[1];
    last_result.status = rec[2][1:0];
    last_result.ed     = rec[3];
    n_results++;
    case (rec[2][1:0])
      RES_HIT:    n_hits++;
      RES_MISS:   n_misses++;
      RES_REJECT: n_rejects++;
      default: ;
    endcase
    check_count++;
    if (expected.size() == 0) begin
      tb_error($sformatf("result record %h %h %h %h, but no result is expected", rec[0], rec[1], rec[2], rec[3]));
      return;
    end
    want = expected.pop_front();
    if (rec[0] !== OUT_MAGIC || rec[1] !== want.tag || rec[2] !== {6'b0, want.status} || rec[3] !== want.ed)
      tb_error($sformatf("result %0d (%s): record %h %h %h %h, expected %h %h %h %h (MAGIC, TAG, STATUS, ED)",
                         n_results, want.name, rec[0], rec[1], rec[2], rec[3], OUT_MAGIC, want.tag,
                         {6'b0, want.status}, want.ed));
  endfunction

  // Waits until every expected result has arrived; fails after `timeout_ns` without progress.
  task automatic wait_results(input real timeout_ns = 2_000_000.0);
    int unsigned seen;
    realtime     t_progress;
    seen       = n_results;
    t_progress = $realtime;
    while (expected.size() != 0) begin
      @(posedge stream_clk);
      if (n_results != seen) begin
        seen       = n_results;
        t_progress = $realtime;
      end else if ($realtime - t_progress > timeout_ns) begin
        tb_error($sformatf("%0d result(s) still expected after %0.0f ns without one, next: %s (tag %h)",
                           expected.size(), timeout_ns, expected[0].name, expected[0].tag));
        expected.delete();
        return;
      end
    end
    // a few more cycles: nothing may follow the last expected record
    repeat (8) @(posedge stream_clk);
    `CHECK_EQ(rec.size(), 0);
  endtask

  // Forget everything in flight: call after a reset of the chip.
  function automatic void stream_forget();
    expected.delete();
    rec.delete();
    si_valid = 1'b0;
    si_data  = '0;
  endfunction

  // ---------------------------------------------------------------- tasks from golden-model cases

  // What the chip must answer for (mode, k, m) given the model's result (D-012).
  //   found/ed: FILTER: genasm_filter_dump's result; WINDOW: genasm_dump's window 0.
  function automatic void expect_model(input logic [7:0] tag, input bit found, input int unsigned ed,
                                       input string name);
    if (found) expect_result(tag, RES_HIT, 8'(ed), name);
    else       expect_result(tag, RES_MISS, 8'hFF, name);
  endfunction

  // Sends one golden-model case as a task and queues the model's result. The mode follows the
  // tool that wrote the case: genasm_filter_dump -> FILTER, genasm_dump -> WINDOW. A WINDOW
  // case must have n and m at most 64, so that the model's window 0 sees the whole text and
  // pattern; the model may go on to further windows after its traceback, the chip does not.
  task automatic run_case(genasm_case c, input logic [7:0] fill = 8'h00);
    logic [7:0] bytes[$];
    logic [7:0] tag;
    bit         mode;
    bit         found;
    int unsigned ed;

    mode = c.is_filter ? MODE_FILTER : MODE_WINDOW;
    if (c.m > PAT_MAX || c.n > TEXT_MAX || c.k > 255 || (!c.is_filter && (c.n > 64 || c.n_win < 1))) begin
      tb_error($sformatf("case %s (n=%0d m=%0d k=%0d) is outside the M1 limits of its mode", c.name, c.n, c.m, c.k));
      return;
    end
    if (c.is_filter) begin
      found = (c.status == 0);
      ed    = c.ed;
    end else begin
      found = (c.win[0].hit_ed !== NONE32);
      ed    = c.win[0].hit_ed;
    end
    tag      = next_tag;
    next_tag = next_tag + tag_step;
    expect_model(tag, found, ed, c.name);
    task_bytes(bytes, tag, mode, c.k, c.pattern, c.text, fill);
    send_bytes(bytes);
  endtask

endmodule
