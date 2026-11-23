// rtl/io/pad_out.sv -- output pad: TSMC PDCDG_H or PDCDG_V used as an output.
//
// HORIZ picks the cell variant: 1 = PDCDG_H, 0 = PDCDG_V (see pad_in.sv).
// Tie-offs as in TSMC Lab/Design/top/rtl/IO_PAD.v: OEN = 0 (driver on), IE = 0 (receiver off),
// C unconnected. The pads are ~100 MHz class: 0.6 to 2.3 ns output delay at SS.

module pad_out #(
  parameter bit HORIZ = 1'b1
) (
  inout  wire  pad,       // chip pin
  input  logic from_core
);

  if (HORIZ) begin : g_h
    PDCDG_H u_pad (
      .I  (from_core),
      .OEN(1'b0),
      .IE (1'b0),
      .PAD(pad),
      .C  ()
    );
  end else begin : g_v
    PDCDG_V u_pad (
      .I  (from_core),
      .OEN(1'b0),
      .IE (1'b0),
      .PAD(pad),
      .C  ()
    );
  end

endmodule
