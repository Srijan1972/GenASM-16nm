// rtl/pc/pc_top.sv -- M0 pipe-cleaner chip: pads + clk_rst_gen + pc_core.
//
// Pad list: docs/spec/spec.md section 2.1. Signal pads only; power pads (PVDD1CDGM/PVDD2CDGM),
// corner cells, pad fillers and bumps are added in P&R (task H-8), as in the TSMC Lab.
//
// Each pad's cell variant (PDCDG_H for the left/right sides, PDCDG_V for top/bottom: TECH(io_side)
// in flow/common/tech.tcl) is one parameter below, so a pad moves to another side of the ring with
// a one-word change. The sides come from the pc_top floorplan (CFG(io_pads) in
// flow/common/design_config.tcl): every signal pad is on the left or right side, so every pad is
// PDCDG_H. P&R stops if a pad's variant does not match its side.
//
// Hierarchy names the flow relies on (SDC, simulation):
//   u_clk_rst_gen/u_pll       N16ADFP_PLL (clock clk_pll is defined on its FOUT pin)
//   u_clk_rst_gen/u_clk_mux   CKMUX2D8BWP16P90 (set_case_analysis on its S pin per mode)
//   u_pc_core/u_sram/u_mem    the SRAM macro

module pc_top (
  input  wire ref_clk,     // 25 MHz reference / bypass clock
  input  wire rst_n,       // active-low reset
  input  wire pll_bypass,  // 1 = core runs on ref_clk
  input  wire pll_pd,      // 1 = PLL powered down
  input  wire spi_sclk,
  input  wire spi_cs_n,
  input  wire spi_mosi,
  output wire spi_miso,
  output wire pll_lock,
  output wire heartbeat
);

  // ---------------------------------------------------------------- pad sides (1 = _H, 0 = _V)
  localparam bit H_REF_CLK    = 1'b1;
  localparam bit H_RST_N      = 1'b1;
  localparam bit H_PLL_BYPASS = 1'b1;
  localparam bit H_PLL_PD     = 1'b1;
  localparam bit H_SPI_SCLK   = 1'b1;
  localparam bit H_SPI_CS_N   = 1'b1;
  localparam bit H_SPI_MOSI   = 1'b1;
  localparam bit H_SPI_MISO   = 1'b1;
  localparam bit H_PLL_LOCK   = 1'b1;
  localparam bit H_HEARTBEAT  = 1'b1;

  // ---------------------------------------------------------------- pads
  logic ref_clk_c, rst_n_c, pll_bypass_c, pll_pd_c, spi_sclk_c, spi_cs_n_c, spi_mosi_c;
  logic spi_miso_c, pll_lock_c, heartbeat_c;

  pad_in  #(.HORIZ(H_REF_CLK))    u_pad_ref_clk    (.pad(ref_clk),    .to_core(ref_clk_c));
  pad_in  #(.HORIZ(H_RST_N))      u_pad_rst_n      (.pad(rst_n),      .to_core(rst_n_c));
  pad_in  #(.HORIZ(H_PLL_BYPASS)) u_pad_pll_bypass (.pad(pll_bypass), .to_core(pll_bypass_c));
  pad_in  #(.HORIZ(H_PLL_PD))     u_pad_pll_pd     (.pad(pll_pd),     .to_core(pll_pd_c));
  pad_in  #(.HORIZ(H_SPI_SCLK))   u_pad_spi_sclk   (.pad(spi_sclk),   .to_core(spi_sclk_c));
  pad_in  #(.HORIZ(H_SPI_CS_N))   u_pad_spi_cs_n   (.pad(spi_cs_n),   .to_core(spi_cs_n_c));
  pad_in  #(.HORIZ(H_SPI_MOSI))   u_pad_spi_mosi   (.pad(spi_mosi),   .to_core(spi_mosi_c));
  pad_out #(.HORIZ(H_SPI_MISO))   u_pad_spi_miso   (.pad(spi_miso),   .from_core(spi_miso_c));
  pad_out #(.HORIZ(H_PLL_LOCK))   u_pad_pll_lock   (.pad(pll_lock),   .from_core(pll_lock_c));
  pad_out #(.HORIZ(H_HEARTBEAT))  u_pad_heartbeat  (.pad(heartbeat),  .from_core(heartbeat_c));

  // ---------------------------------------------------------------- clocks and resets
  logic clk_core, rst_core_n, rst_spi_n;

  clk_rst_gen u_clk_rst_gen (
    .ref_clk   (ref_clk_c),
    .rst_n     (rst_n_c),
    .pll_bypass(pll_bypass_c),
    .pll_pd    (pll_pd_c),
    .pll_lock  (pll_lock_c),
    .clk_core  (clk_core),
    .rst_core_n(rst_core_n),
    .rst_spi_n (rst_spi_n)
  );

  // ---------------------------------------------------------------- core
  pc_core u_pc_core (
    .clk       (clk_core),
    .rst_n     (rst_core_n),
    .spi_rst_n (rst_spi_n),
    .spi_sclk  (spi_sclk_c),
    .spi_cs_n  (spi_cs_n_c),
    .spi_mosi  (spi_mosi_c),
    .spi_miso  (spi_miso_c),
    .pll_lock  (pll_lock_c),
    .pll_bypass(pll_bypass_c),
    .heartbeat (heartbeat_c)
  );

endmodule
