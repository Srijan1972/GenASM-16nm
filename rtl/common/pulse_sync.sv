// rtl/common/pulse_sync.sv -- toggle-based pulse (request) synchronizer.
//
// Each src_clk rising edge with src_pulse = 1 is one event. The source flips src_tgl; the
// destination synchronizes the level (sync2) and turns each change into a one-cycle dst_pulse,
// two to three dst_clk cycles later.
//
// Rules:
//   * Events must be at least three dst_clk cycles apart, or two of them merge (two flips
//     cancel). A source that cannot guarantee this needs flow control: the destination returns an
//     acknowledge toggle, the source synchronizes it and compares it with src_tgl before it sends
//     the next event (spi_slave does this).
//   * src_pulse may be combinational in the src_clk domain; it is sampled at the rising edge.
//   * Data that goes with an event must be stable from the src_clk edge that flips src_tgl until
//     the destination has used it (the SDC bounds that path with set_max_delay -datapath_only).
//   * If only the destination is reset while src_tgl = 1, the destination sees one event when it
//     leaves reset.

module pulse_sync (
  input  logic src_clk,
  input  logic src_rst_n,   // asynchronous, active low
  input  logic src_pulse,   // 1 at a src_clk rising edge = one event
  output logic src_tgl,     // request level: flips once per event
  input  logic dst_clk,
  input  logic dst_rst_n,   // asynchronous, active low
  output logic dst_pulse    // one dst_clk cycle per event
);

  always_ff @(posedge src_clk or negedge src_rst_n) begin
    if (!src_rst_n)     src_tgl <= 1'b0;
    else if (src_pulse) src_tgl <= ~src_tgl;
  end

  logic tgl_s;  // src_tgl in the dst_clk domain
  logic tgl_q;  // tgl_s one cycle later

  sync2 #(.WIDTH(1)) u_sync (
    .clk  (dst_clk),
    .rst_n(dst_rst_n),
    .d    (src_tgl),
    .q    (tgl_s)
  );

  always_ff @(posedge dst_clk or negedge dst_rst_n) begin
    if (!dst_rst_n) tgl_q <= 1'b0;
    else            tgl_q <= tgl_s;
  end

  assign dst_pulse = tgl_s ^ tgl_q;

endmodule
