// rtl/common/icg.sv -- integrated clock gate.
//
// gclk = clk while the enable (en | test_en), sampled while clk is low, is 1; otherwise gclk
// stays low. Glitch-free for enables that change while clk is high.
//
// For Genus (which predefines SYNTHESIS): instantiates CKLNQD1BWP16P90LVT as u_cklnq. The
// flow must preserve it (dont_touch / .preserve). Note that TSMC's dont_use list contains CK*:
// that does not affect explicitly instantiated cells, but it stops Genus from inserting clock
// gates on its own. Tell Haseeb before relying on automatic clock gating.
// RTL simulation: a latch-based behavioral model, so unit tests need no standard-cell models.

module icg (
  input  logic clk,
  input  logic en,       // functional enable
  input  logic test_en,  // scan/test: forces the clock on
  output logic gclk
);

`ifdef SYNTHESIS

  CKLNQD1BWP16P90LVT u_cklnq (
    .CP(clk),
    .E (en),
    .TE(test_en),
    .Q (gclk)
  );

`else

  logic en_l;

  always_latch begin
    if (!clk) en_l <= en | test_en;
  end

  assign gclk = clk & en_l;

`endif

endmodule
