// rtl/top/clk_rst_gen.sv -- core clock (PLL or bypass) and the per-domain resets.
//
// Modeled on TSMC Lab/Design/top/rtl/CLK_GEN.v and N16_ADFP.v (decision D-003).
//
// PLL: FIN = ref_clk (25 MHz), R = 0, F = 39, OD = 3'b001:
//   FREF = FIN/(R+1) = 25 MHz, FVCO = FREF * 2(F+1) = 2 GHz, FOUT = FVCO/2 = 1 GHz.
//   BP (the PLL's own bypass) is tied to 0; bypass is the clock mux below. Unused pins are tied
//   to 0 as in N16_ADFP.v. PD comes from the pll_pd pad; LD drives the pll_lock pad and the
//   STATUS register (through a synchronizer in the core).
//
// Clock mux: CKMUX2D8BWP16P90 u_clk_mux, instantiated so that synthesis cannot restructure the
// clock path. The flow must preserve it (dont_touch). Polarity: S = pll_bypass, so
//   pll_bypass = 0 -> clk_core = PLL FOUT (func mode),  pll_bypass = 1 -> clk_core = ref_clk.
// The SDC selects one input per constraint mode with set_case_analysis on u_clk_mux/S.
// pll_bypass is a static strap: change it only while rst_n is low, or the core clock glitches.
//
// Resets (spec section 6):
//   * rst_core_n: reset_sync on clk_core. Asserted while rst_n = 0, and while the PLL is not
//     locked unless pll_bypass = 1. clk_core must run for it to deassert.
//   * rst_spi_n: rst_n itself. The SPI logic has no free-running clock (sclk only toggles during
//     a transaction), so its reset is asserted and deasserted asynchronously; spi_slave treats
//     cs_n = 1 as idle. Deassert rst_n at least one sclk period before the first transaction.
//
// Simulation: the PLL model's PseudoMode parameter (default 0) is left alone here; tests that
// want the 3 us lock time override it with
//   -defparam <tb path>.u_clk_rst_gen.u_pll.PseudoMode=1
// The PLL model has supply pins (AHVDD/AHVSS/DVDD/DVSS) that must be 1/0 or it reports a power
// error and never locks. In the .lib they are pg_pins, not signal pins, so they are connected
// only outside synthesis (SYNTHESIS is predefined by Genus; LEC must read the RTL with it too).

module clk_rst_gen (
  input  logic ref_clk,     // 25 MHz from the pad: PLL reference and bypass clock
  input  logic rst_n,       // from the pad: asynchronous, active low
  input  logic pll_bypass,  // from the pad: 1 = clk_core runs on ref_clk
  input  logic pll_pd,      // from the pad: 1 = PLL powered down
  output logic pll_lock,    // PLL LD, not synchronized
  output logic clk_core,    // 1 GHz from the PLL, or ref_clk in bypass
  output logic rst_core_n,  // clk_core domain: asynchronous assert, synchronous deassert
  output logic rst_spi_n    // SPI (sclk) domain: asynchronous assert and deassert
);

  logic pll_fout;

`ifndef SYNTHESIS
  supply1 pll_vdd;
  supply0 pll_vss;
`endif

  N16ADFP_PLL u_pll (
`ifndef SYNTHESIS
    .AHVDD  (pll_vdd),
    .AHVSS  (pll_vss),
    .DVDD   (pll_vdd),
    .DVSS   (pll_vss),
`endif
    .FIN    (ref_clk),
    // R[4:0] = 0: reference divider 1
    .R0     (1'b0),
    .R1     (1'b0),
    .R2     (1'b0),
    .R3     (1'b0),
    .R4     (1'b0),
    // F[6:0] = 39 = 7'b010_0111: feedback divider 2 * (39 + 1) = 80
    .F0     (1'b1),
    .F1     (1'b1),
    .F2     (1'b1),
    .F3     (1'b0),
    .F4     (1'b0),
    .F5     (1'b1),
    .F6     (1'b0),
    .F7     (1'b0),
    // OD = 3'b001: output divider (1 + 1)(1 + 0)(1 + 0) = 2
    .OD0    (1'b1),
    .OD1    (1'b0),
    .OD2    (1'b0),
    .PD     (pll_pd),
    .BP     (1'b0),
    .VOPT0  (1'b0),
    .VOPT1  (1'b0),
    .VOPT2  (1'b0),
    .RCON_S0(1'b0),
    .RCON_S1(1'b0),
    .RCON_S2(1'b0),
    .N25POFF(1'b0),
    .N25PON (1'b0),
    .N50PON (1'b0),
    .LD     (pll_lock),
    .FOUT   (pll_fout)
  );

  CKMUX2D8BWP16P90 u_clk_mux (
    .I0(pll_fout),
    .I1(ref_clk),
    .S (pll_bypass),
    .Z (clk_core)
  );

  logic core_rst_req_n;  // 0 = hold the core in reset
  assign core_rst_req_n = rst_n & (pll_lock | pll_bypass);

  reset_sync u_rst_core_sync (
    .clk      (clk_core),
    .rst_n_in (core_rst_req_n),
    .rst_n_out(rst_core_n)
  );

  assign rst_spi_n = rst_n;

endmodule
