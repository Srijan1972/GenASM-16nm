// rtl/io/pad_in.sv -- input pad: TSMC PDCDG_H or PDCDG_V used as an input.
//
// HORIZ picks the cell variant: 1 = PDCDG_H, 0 = PDCDG_V. Which one a pad needs depends on the
// side of the pad ring it sits on (Haseeb's floorplan), so the top level sets it per pad and a
// pad moves between sides with a one-word change.
// Tie-offs as in TSMC Lab/Design/top/rtl/IO_PAD.v: I = 0, OEN = 1 (driver off), IE = 1.
// Power pads, corner cells and pad fillers are not RTL; P&R adds them (task H-8).

module pad_in #(
  parameter bit HORIZ = 1'b1
) (
  inout  wire  pad,      // chip pin
  output logic to_core
);

  if (HORIZ) begin : g_h
    PDCDG_H u_pad (
      .I  (1'b0),
      .OEN(1'b1),
      .IE (1'b1),
      .PAD(pad),
      .C  (to_core)
    );
  end else begin : g_v
    PDCDG_V u_pad (
      .I  (1'b0),
      .OEN(1'b1),
      .IE (1'b1),
      .PAD(pad),
      .C  (to_core)
    );
  end

endmodule
