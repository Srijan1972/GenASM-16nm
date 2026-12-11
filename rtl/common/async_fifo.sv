// rtl/common/async_fifo.sv -- asynchronous FIFO with gray-code pointers (Cummings, SNUG 2002).
//
// Write side in wclk, read side in rclk, any frequency ratio. DEPTH must be a power of two, at
// least 4. The read side is first-word-fall-through: rdata is the oldest entry whenever
// rempty = 0, and rget = 1 removes it at the next rclk edge.
//
//   * wput while wfull and rget while rempty are ignored (no overflow, no underflow).
//   * wfull and rempty are conservative: each side sees the other's pointer two cycles late, so
//     wfull can stay 1 (rempty can stay 1) for up to three cycles after space (data) appeared.
//   * Assert both resets together; each side resets asynchronously.
//
// CDC: the gray pointers cross through sync2 (flops *_sync_q1/_q2). The storage is written in
// wclk and read combinationally in rclk; an entry is only read after its write pointer has been
// synchronized, so it is stable by then. The SDC bounds fifo_mem -> rclk paths with
// set_max_delay -ignore_clock_latency and cuts their hold check (D-011; genasm_top.sdc, spec
// section 6.3). The storage is flops; M1 sizes are small.
//
// Reset values follow D-002 (async clear only): the empty flag is stored inverted (rnempty_q).

module async_fifo #(
  parameter int WIDTH = 8,
  parameter int DEPTH = 8
) (
  // write side
  input  logic             wclk,
  input  logic             wrst_n,  // asynchronous, active low
  input  logic             wput,    // push wdata at the next wclk edge (ignored if wfull)
  input  logic [WIDTH-1:0] wdata,
  output logic             wfull,
  // read side
  input  logic             rclk,
  input  logic             rrst_n,  // asynchronous, active low
  input  logic             rget,    // pop the head at the next rclk edge (ignored if rempty)
  output logic [WIDTH-1:0] rdata,   // head of the FIFO, valid when rempty = 0
  output logic             rempty
);

  localparam int AW = $clog2(DEPTH);

`ifndef SYNTHESIS
  initial begin
    if (DEPTH < 4 || (DEPTH & (DEPTH - 1)) != 0)
      $fatal(1, "async_fifo %m: DEPTH = %0d must be a power of two >= 4", DEPTH);
  end
`endif

  logic [WIDTH-1:0] fifo_mem [DEPTH];

  // ---------------------------------------------------------------- write side (wclk)
  logic [AW:0] wbin_q, wgray_q;   // write pointer, binary and gray, one extra wrap bit
  logic [AW:0] rgray_ws;          // read pointer (gray) synchronized into wclk
  logic        wfull_q;
  logic        wpush;
  logic [AW:0] wbin_next, wgray_next;

  assign wpush      = wput & ~wfull_q;
  assign wbin_next  = wbin_q + (AW + 1)'(wpush);
  assign wgray_next = (wbin_next >> 1) ^ wbin_next;

  always_ff @(posedge wclk) begin
    if (wpush) fifo_mem[wbin_q[AW-1:0]] <= wdata;
  end

  always_ff @(posedge wclk or negedge wrst_n) begin
    if (!wrst_n) begin
      wbin_q  <= '0;
      wgray_q <= '0;
      wfull_q <= 1'b0;
    end else begin
      wbin_q  <= wbin_next;
      wgray_q <= wgray_next;
      // Full: the next write pointer equals the read pointer with the two MSBs inverted.
      wfull_q <= (wgray_next == {~rgray_ws[AW:AW-1], rgray_ws[AW-2:0]});
    end
  end

  assign wfull = wfull_q;

  // ---------------------------------------------------------------- read side (rclk)
  logic [AW:0] rbin_q, rgray_q;   // read pointer, binary and gray
  logic [AW:0] wgray_rs;          // write pointer (gray) synchronized into rclk
  logic        rnempty_q;         // 1 = not empty
  logic        rpop;
  logic [AW:0] rbin_next, rgray_next;

  assign rpop       = rget & rnempty_q;
  assign rbin_next  = rbin_q + (AW + 1)'(rpop);
  assign rgray_next = (rbin_next >> 1) ^ rbin_next;

  always_ff @(posedge rclk or negedge rrst_n) begin
    if (!rrst_n) begin
      rbin_q    <= '0;
      rgray_q   <= '0;
      rnempty_q <= 1'b0;
    end else begin
      rbin_q    <= rbin_next;
      rgray_q   <= rgray_next;
      rnempty_q <= (rgray_next != wgray_rs);
    end
  end

  assign rempty = ~rnempty_q;
  assign rdata  = fifo_mem[rbin_q[AW-1:0]];

  // ---------------------------------------------------------------- pointer synchronizers
  sync2 #(.WIDTH(AW + 1)) u_wptr_sync (
    .clk  (rclk),
    .rst_n(rrst_n),
    .d    (wgray_q),
    .q    (wgray_rs)
  );

  sync2 #(.WIDTH(AW + 1)) u_rptr_sync (
    .clk  (wclk),
    .rst_n(wrst_n),
    .d    (rgray_q),
    .q    (rgray_ws)
  );

endmodule
