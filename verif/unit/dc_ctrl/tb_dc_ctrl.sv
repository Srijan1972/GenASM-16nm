// verif/unit/dc_ctrl/tb_dc_ctrl.sv -- unit test of rtl/dc/dc_ctrl.sv with rtl/dc/dc_sram.sv
// and the array (task L1-2; "Done when" of S1-5), without the streams and the SPI.
//
// Runs twice from the unit regression: as `dc_ctrl` with the TSMC macro models of the eight
// DC-SRAM banks and as `dc_ctrl_behav` with +define+GENASM_SRAM_BEHAV. Both must give the
// same results, which shows the controller never depends on anything the two SRAM models do
// differently (a read of the row being written, contents before the first write).
//
// A model of stream_rx sends each task as tokens (spec 8.3): one TOK_HDR, then the pattern
// and the text bases, with random gaps; rejected headers (hdr_bad, no payload) in between. A
// model of stream_tx takes the results with random stalls. Checked for every task:
//   * the result, tag, status and edit distance, equals the C model's (FILTER:
//     genasm_filter_dump; WINDOW: genasm_dump's window 0), RES_REJECT for a rejected header,
//     in the order of the headers although two tasks are in the controller at a time;
//   * last_cycles is about n + 70 (spec 4.5); ev_done once per result;
//   * a header is only taken into a free slot (tok_ready), and at the end both slots are
//     free and dc_busy is 0.
// Tasks include texts of 1000 to 9000 bases and the corner cases (texts of 4096 and 4097
// bases, in two banks; all 64 levels at m = 64).

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_pkg::*;
  import genasm_tb_pkg::*;

  `TB_WAVES

  localparam int D_W = $clog2(NUM_PE);

  logic clk = 1'b0;
  always #0.5 clk = ~clk;
  logic rst_n = 1'b0;

  // tokens
  logic        tok_valid = 1'b0, tok_last = 1'b0, hdr_mode = 1'b0, hdr_bad = 1'b0;
  wire         tok_ready;
  tok_kind_t   tok_kind = TOK_HDR;
  logic [1:0]  tok_base = '0;
  logic [7:0]  hdr_tag = '0, hdr_k = '0;
  logic [6:0]  hdr_m = '0;
  logic [14:0] hdr_n = '0;
  // results
  wire         res_valid, dc_busy, ev_done;
  logic        res_ready = 1'b0;
  wire  [7:0]  res_tag, res_ed;
  res_status_t res_status;
  wire  [1:0]  slot_full;
  wire  [31:0] last_cycles;
  // controller <-> DC-SRAM, array
  wire             sram_we, sram_re, m_rvalid, m_rtag;
  wire [DC_AW-1:0] sram_waddr, sram_raddr;
  bv_t             sram_wdata, sram_rdata;
  wire             a_valid, a_first, a_last, a_mode, a_res_valid, a_res_found;
  wire [D_W-1:0]   a_dmax, a_res_ed;
  wire [5:0]       a_msb;
  bv_t             a_pm;

  dc_ctrl u_dc_ctrl (
    .clk        (clk),
    .rst_n      (rst_n),
    .tok_valid  (tok_valid),
    .tok_ready  (tok_ready),
    .tok_kind   (tok_kind),
    .tok_base   (tok_base),
    .tok_last   (tok_last),
    .hdr_tag    (hdr_tag),
    .hdr_mode   (hdr_mode),
    .hdr_k      (hdr_k),
    .hdr_m      (hdr_m),
    .hdr_n      (hdr_n),
    .hdr_bad    (hdr_bad),
    .sram_we    (sram_we),
    .sram_waddr (sram_waddr),
    .sram_wdata (sram_wdata),
    .sram_re    (sram_re),
    .sram_raddr (sram_raddr),
    .sram_rvalid(m_rvalid & ~m_rtag),
    .sram_rdata (sram_rdata),
    .a_valid    (a_valid),
    .a_first    (a_first),
    .a_last     (a_last),
    .a_mode     (a_mode),
    .a_dmax     (a_dmax),
    .a_msb      (a_msb),
    .a_pm       (a_pm),
    .a_res_valid(a_res_valid),
    .a_res_found(a_res_found),
    .a_res_ed   (a_res_ed),
    .res_valid  (res_valid),
    .res_ready  (res_ready),
    .res_tag    (res_tag),
    .res_status (res_status),
    .res_ed     (res_ed),
    .slot_full  (slot_full),
    .dc_busy    (dc_busy),
    .ev_done    (ev_done),
    .last_cycles(last_cycles)
  );

  // As in genasm_core: the read port without the SPI readback.
  dc_sram u_dc_sram (
    .clk    (clk),
    .rst_n  (rst_n),
    .we     (sram_we),
    .waddr  (sram_waddr),
    .wdata  (sram_wdata),
    .re     (sram_re),
    .raddr  (sram_raddr),
    .rtag_in(1'b0),
    .rvalid (m_rvalid),
    .rtag   (m_rtag),
    .rdata  (sram_rdata)
  );

  dc_array #(.PASSES(1)) u_dc_array (
    .clk      (clk),
    .rst_n    (rst_n),
    .in_valid (a_valid),
    .in_first (a_first),
    .in_last  (a_last),
    .in_mode  (a_mode),
    .in_pass  (1'b0),
    .in_dmax  (a_dmax),
    .in_msb   (a_msb),
    .in_pm    (a_pm),
    .in_r     ('1),
    .in_old   ('1),
    .in_found (1'b0),
    .in_ed    ('0),
    .out_valid(),
    .out_first(),
    .out_last (),
    .out_pass (),
    .out_r    (),
    .out_old  (),
    .out_found(),
    .out_ed   (),
    .res_valid(a_res_valid),
    .res_found(a_res_found),
    .res_ed   (a_res_ed)
  );

  // ---------------------------------------------------------------- expected results
  typedef struct {
    logic [7:0]  tag;
    res_status_t status;
    logic [7:0]  ed;
    int unsigned n;       // text length, 0 for a rejected header
    string       name;
  } result_t;

  result_t     expected[$];
  int unsigned n_results = 0, n_hits = 0, n_misses = 0, n_rejects = 0, n_ev_done = 0;
  int unsigned res_stall_pct = 30;

  always @(posedge clk) begin
    if (rst_n) begin
      if (ev_done === 1'b1) n_ev_done++;
      if (res_valid === 1'b1 && res_ready) begin
        result_t want;
        n_results++;
        check_count++;
        if (expected.size() == 0) begin
          tb_error($sformatf("result tag %h status %0d ed %0d, but none is expected", res_tag, res_status, res_ed));
        end else begin
          want = expected.pop_front();
          if (res_tag !== want.tag || res_status !== want.status || res_ed !== want.ed)
            tb_error($sformatf("result %0d (%s): tag %h status %0d ed %0d, expected tag %h status %0d ed %0d", n_results,
                               want.name, res_tag, res_status, res_ed, want.tag, want.status, want.ed));
          case (want.status)
            RES_HIT:    n_hits++;
            RES_MISS:   n_misses++;
            RES_REJECT: n_rejects++;
            default: ;
          endcase
          // spec 4.5: about n + 70 cycles from the start of a run to its result
          if (want.n != 0) begin
            check_count++;
            if (last_cycles < want.n + 64 || last_cycles > want.n + 80)
              tb_error($sformatf("%s: last_cycles = %0d for a text of %0d bases", want.name, last_cycles, want.n));
          end
        end
      end
      res_ready <= ($urandom_range(99) >= res_stall_pct);
    end
  end

  // ---------------------------------------------------------------- tokens
  int unsigned tok_gap_pct = 20;
  logic [7:0]  next_tag = 8'h10;

  // One token: offered until taken, with idle cycles in front of some.
  task automatic send_token(input tok_kind_t kind, input logic [1:0] base, input logic last);
    while ($urandom_range(99) < tok_gap_pct) @(posedge clk);
    tok_kind  <= kind;
    tok_base  <= base;
    tok_last  <= last;
    tok_valid <= 1'b1;
    do @(posedge clk); while (tok_ready !== 1'b1);
    tok_valid <= 1'b0;
  endtask

  task automatic send_case(genasm_case c);
    result_t r;
    bit      found;
    int unsigned ed;

    if (c.is_filter) begin
      found = (c.status == 0);
      ed    = c.ed;
    end else begin
      found = (c.win[0].hit_ed !== NONE32);
      ed    = c.win[0].hit_ed;
    end
    r.tag    = next_tag;
    r.status = found ? RES_HIT : RES_MISS;
    r.ed     = found ? 8'(ed) : 8'hFF;
    r.n      = c.n;
    r.name   = c.name;
    expected.push_back(r);

    hdr_tag  <= next_tag;
    hdr_mode <= !c.is_filter;        // DC_FILTER = 0, DC_WINDOW = 1
    hdr_k    <= 8'(c.k);
    hdr_m    <= 7'(c.m);
    hdr_n    <= 15'(c.n);
    hdr_bad  <= 1'b0;
    next_tag  = next_tag + 8'd3;
    send_token(TOK_HDR, 2'b00, 1'b0);
    foreach (c.pattern[j]) send_token(TOK_PAT, c.pattern[j], j == c.m - 1);
    foreach (c.text[i])    send_token(TOK_TXT, c.text[i], i == c.n - 1);
  endtask

  // A header stream_rx rejected: no payload tokens; the fields other than the tag mean nothing.
  task automatic send_rejected();
    result_t r;
    r.tag    = next_tag;
    r.status = RES_REJECT;
    r.ed     = 8'hFF;
    r.n      = 0;
    r.name   = "rejected header";
    expected.push_back(r);
    hdr_tag  <= next_tag;
    hdr_mode <= 1'($urandom());
    hdr_k    <= 8'($urandom());
    hdr_m    <= 7'($urandom());
    hdr_n    <= 15'($urandom());
    hdr_bad  <= 1'b1;
    next_tag  = next_tag + 8'd3;
    send_token(TOK_HDR, 2'b00, 1'b0);
    hdr_bad  <= 1'b0;
  endtask

  // A header token may only be taken into a free slot.
  always @(posedge clk) begin
    if (rst_n && tok_valid && tok_ready === 1'b1 && tok_kind == TOK_HDR)
      `CHECK_TRUE(slot_full !== 2'b11);
  end

  genasm_case cases[$];

  task automatic load_set(input string dir);
    string      names[$];
    genasm_case c;
    read_case_names(dir, names);
    foreach (names[x]) begin
      c = new();
      if (c.load(dir, names[x])) cases.push_back(c);
    end
  endtask

  task automatic run_all(input int unsigned gap, input int unsigned stall);
    int unsigned order[];
    order = new[cases.size()];
    foreach (order[x]) order[x] = x;
    order.shuffle();
    tok_gap_pct   = gap;
    res_stall_pct = stall;
    foreach (order[x]) begin
      send_case(cases[order[x]]);
      if ($urandom_range(9) == 0) send_rejected();
    end
    fork
      begin
        fork
          wait (expected.size() == 0);
          begin
            #2_000_000.0;
            tb_error($sformatf("%0d results still expected", expected.size()));
            expected.delete();
          end
        join_any
        disable fork;
      end
    join
    repeat (20) @(posedge clk);
    `CHECK_EQ(slot_full, 2'b00);
    `CHECK_EQ(dc_busy, 1'b0);
    `CHECK_EQ(res_valid, 1'b0);
  endtask

  initial tb_watchdog(50ms);

  initial begin
    load_set("vectors_filter");
    load_set("vectors_window");
    load_set("vectors_corners");
    `CHECK_TRUE(cases.size() >= 150);

    repeat (4) @(posedge clk);
    rst_n = 1'b1;
    repeat (2) @(posedge clk);
    `CHECK_EQ(slot_full, 2'b00);
    `CHECK_EQ(dc_busy, 1'b0);

    run_all(20, 30);   // gaps between tokens, a result taker that stalls
    run_all(0, 0);     // a token every cycle: the loader fills a slot while the other runs
    run_all(0, 95);    // results wait: both slots fill and the loader must wait

    $display("%0d results: %0d hits, %0d misses, %0d rejected headers", n_results, n_hits, n_misses, n_rejects);
    `CHECK_EQ(n_ev_done, n_results);
    `CHECK_TRUE(n_hits > 350 && n_misses > 40 && n_rejects > 20);
    tb_finish();
  end

endmodule
