// flow/gls/gls_reset_mon.sv -- logs every change of the DUT's reset state during gate-level
// simulation, so that flow/gls/gls_result.py can tell timing violations that happen while
// the design is in reset from those in normal operation. Compiled as a second top-level module
// by flow/gls/run.sh with +define+GLS_RST=<expression>: 0 = in reset, 1 = in operation. The
// expression comes from verif/regress/gls.list, e.g. tb.rst_n, or for pc_top
// tb.h.rst_n&(tb.h.pll_bypass|(tb.h.pll_lock&~tb.h.pll_pd)).
//
// Log line:  GLS_RESET <value> <time in ps>

module gls_reset_mon;
  timeunit 1ns;
  timeprecision 1ps;

  initial #0 $display("GLS_RESET %b %0.0f", `GLS_RST, $realtime * 1000.0);
  always @(`GLS_RST) $display("GLS_RESET %b %0.0f", `GLS_RST, $realtime * 1000.0);
endmodule
