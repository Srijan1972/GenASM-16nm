// rtl/top/genasm_top.sv -- M1 chip: pads + clk_rst_gen + stream reset + genasm_core.
//
// Pad list: docs/spec/spec.md section 2.2 (D-013). 31 signal pads; power pads (PVDD1CDGM,
// PVDD2CDGM), corner cells, pad fillers and bumps are added in P&R, as for pc_top.
//
// Each pad's cell variant is a parameter below (1 = PDCDG_H for the left and right sides,
// 0 = PDCDG_V for the bottom and top: TECH(io_side) in flow/common/tech.tcl), one bit per pad,
// so a pad moves to another side with a one-bit change. The values are the proposal of spec
// section 2.2 (clock, reset and PLL pads on the left next to the PLL, SPI on the right, the input
// stream on the bottom, the output stream on the top); Haseeb's floorplan (D-014, CFG(io_pads))
// decides, and P&R stops if a pad's variant does not match its side.
//
// Hierarchy names the flow relies on (SDC, simulation), unchanged from pc_top:
//   u_clk_rst_gen/u_pll       N16ADFP_PLL (clock clk_pll is defined on its FOUT pin)
//   u_clk_rst_gen/u_clk_mux   CKMUX2D8BWP16P90 (set_case_analysis on its S pin per mode)
// New in M1:
//   u_rst_stream_sync         reset_sync on clk_stream (spec section 6.2)
//   u_genasm_core/u_dc_sram/u_bank<0..7>/u_mem   the eight DC-SRAM macros (TS6)
//   u_genasm_core/u_dc_array/g_pe[x].u_pe        PE x
//
// Stream-domain reset (spec section 6.2): rst_stream_n is a reset_sync on clk_stream of the same
// request as the core reset, rst_n & (pll_lock | pll_bypass). The two sides of each async FIFO
// are therefore reset together, also when the PLL loses lock, and the gate-level reset expression
// stays the one of pc_top. stream_clk must run for the stream reset to deassert.

module genasm_top (
  input  wire       ref_clk,     // 25 MHz reference / bypass clock
  input  wire       rst_n,       // active-low reset
  input  wire       pll_bypass,  // 1 = core runs on ref_clk (static strap)
  input  wire       pll_pd,      // 1 = PLL powered down
  input  wire       spi_sclk,
  input  wire       spi_cs_n,
  input  wire       spi_mosi,
  output wire       spi_miso,
  output wire       pll_lock,
  output wire       heartbeat,
  input  wire       stream_clk,  // ~100 MHz, both streams
  input  wire [7:0] si_data,     // input stream (tasks)
  input  wire       si_valid,
  output wire       si_ready,
  output wire [7:0] so_data,     // output stream (results)
  output wire       so_valid,
  input  wire       so_ready
);

  // ---------------------------------------------------------------- pad sides (1 = _H, 0 = _V)
  localparam bit       H_REF_CLK    = 1'b1;   // left
  localparam bit       H_RST_N      = 1'b1;   // left
  localparam bit       H_PLL_BYPASS = 1'b1;   // left
  localparam bit       H_PLL_PD     = 1'b1;   // left
  localparam bit       H_PLL_LOCK   = 1'b1;   // left
  localparam bit       H_HEARTBEAT  = 1'b1;   // left
  localparam bit       H_SPI_SCLK   = 1'b1;   // right
  localparam bit       H_SPI_CS_N   = 1'b1;   // right
  localparam bit       H_SPI_MOSI   = 1'b1;   // right
  localparam bit       H_SPI_MISO   = 1'b1;   // right
  localparam bit       H_STREAM_CLK = 1'b0;   // bottom
  localparam bit [7:0] H_SI_DATA    = 8'h00;  // bottom
  localparam bit       H_SI_VALID   = 1'b0;   // bottom
  localparam bit       H_SI_READY   = 1'b0;   // bottom
  localparam bit [7:0] H_SO_DATA    = 8'h00;  // top
  localparam bit       H_SO_VALID   = 1'b0;   // top
  localparam bit       H_SO_READY   = 1'b0;   // top

  // ---------------------------------------------------------------- pads
  logic       ref_clk_c, rst_n_c, pll_bypass_c, pll_pd_c, spi_sclk_c, spi_cs_n_c, spi_mosi_c;
  logic       spi_miso_c, pll_lock_c, heartbeat_c;
  logic       stream_clk_c, si_valid_c, si_ready_c, so_valid_c, so_ready_c;
  logic [7:0] si_data_c, so_data_c;

  pad_in  #(.HORIZ(H_REF_CLK))    u_pad_ref_clk    (.pad(ref_clk),    .to_core(ref_clk_c));
  pad_in  #(.HORIZ(H_RST_N))      u_pad_rst_n      (.pad(rst_n),      .to_core(rst_n_c));
  pad_in  #(.HORIZ(H_PLL_BYPASS)) u_pad_pll_bypass (.pad(pll_bypass), .to_core(pll_bypass_c));
  pad_in  #(.HORIZ(H_PLL_PD))     u_pad_pll_pd     (.pad(pll_pd),     .to_core(pll_pd_c));
  pad_out #(.HORIZ(H_PLL_LOCK))   u_pad_pll_lock   (.pad(pll_lock),   .from_core(pll_lock_c));
  pad_out #(.HORIZ(H_HEARTBEAT))  u_pad_heartbeat  (.pad(heartbeat),  .from_core(heartbeat_c));
  pad_in  #(.HORIZ(H_SPI_SCLK))   u_pad_spi_sclk   (.pad(spi_sclk),   .to_core(spi_sclk_c));
  pad_in  #(.HORIZ(H_SPI_CS_N))   u_pad_spi_cs_n   (.pad(spi_cs_n),   .to_core(spi_cs_n_c));
  pad_in  #(.HORIZ(H_SPI_MOSI))   u_pad_spi_mosi   (.pad(spi_mosi),   .to_core(spi_mosi_c));
  pad_out #(.HORIZ(H_SPI_MISO))   u_pad_spi_miso   (.pad(spi_miso),   .from_core(spi_miso_c));
  pad_in  #(.HORIZ(H_STREAM_CLK)) u_pad_stream_clk (.pad(stream_clk), .to_core(stream_clk_c));
  pad_in  #(.HORIZ(H_SI_VALID))   u_pad_si_valid   (.pad(si_valid),   .to_core(si_valid_c));
  pad_out #(.HORIZ(H_SI_READY))   u_pad_si_ready   (.pad(si_ready),   .from_core(si_ready_c));
  pad_out #(.HORIZ(H_SO_VALID))   u_pad_so_valid   (.pad(so_valid),   .from_core(so_valid_c));
  pad_in  #(.HORIZ(H_SO_READY))   u_pad_so_ready   (.pad(so_ready),   .to_core(so_ready_c));

  // Bus pads: u_pad_si_data0 .. u_pad_si_data7, u_pad_so_data0 .. u_pad_so_data7 (no brackets in
  // the instance names, for the floorplan scripts).
  pad_in  #(.HORIZ(H_SI_DATA[0])) u_pad_si_data0 (.pad(si_data[0]), .to_core(si_data_c[0]));
  pad_in  #(.HORIZ(H_SI_DATA[1])) u_pad_si_data1 (.pad(si_data[1]), .to_core(si_data_c[1]));
  pad_in  #(.HORIZ(H_SI_DATA[2])) u_pad_si_data2 (.pad(si_data[2]), .to_core(si_data_c[2]));
  pad_in  #(.HORIZ(H_SI_DATA[3])) u_pad_si_data3 (.pad(si_data[3]), .to_core(si_data_c[3]));
  pad_in  #(.HORIZ(H_SI_DATA[4])) u_pad_si_data4 (.pad(si_data[4]), .to_core(si_data_c[4]));
  pad_in  #(.HORIZ(H_SI_DATA[5])) u_pad_si_data5 (.pad(si_data[5]), .to_core(si_data_c[5]));
  pad_in  #(.HORIZ(H_SI_DATA[6])) u_pad_si_data6 (.pad(si_data[6]), .to_core(si_data_c[6]));
  pad_in  #(.HORIZ(H_SI_DATA[7])) u_pad_si_data7 (.pad(si_data[7]), .to_core(si_data_c[7]));
  pad_out #(.HORIZ(H_SO_DATA[0])) u_pad_so_data0 (.pad(so_data[0]), .from_core(so_data_c[0]));
  pad_out #(.HORIZ(H_SO_DATA[1])) u_pad_so_data1 (.pad(so_data[1]), .from_core(so_data_c[1]));
  pad_out #(.HORIZ(H_SO_DATA[2])) u_pad_so_data2 (.pad(so_data[2]), .from_core(so_data_c[2]));
  pad_out #(.HORIZ(H_SO_DATA[3])) u_pad_so_data3 (.pad(so_data[3]), .from_core(so_data_c[3]));
  pad_out #(.HORIZ(H_SO_DATA[4])) u_pad_so_data4 (.pad(so_data[4]), .from_core(so_data_c[4]));
  pad_out #(.HORIZ(H_SO_DATA[5])) u_pad_so_data5 (.pad(so_data[5]), .from_core(so_data_c[5]));
  pad_out #(.HORIZ(H_SO_DATA[6])) u_pad_so_data6 (.pad(so_data[6]), .from_core(so_data_c[6]));
  pad_out #(.HORIZ(H_SO_DATA[7])) u_pad_so_data7 (.pad(so_data[7]), .from_core(so_data_c[7]));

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

  logic stream_rst_req_n, rst_stream_n;
  assign stream_rst_req_n = rst_n_c & (pll_lock_c | pll_bypass_c);  // as clk_rst_gen's core request

  reset_sync u_rst_stream_sync (
    .clk      (stream_clk_c),
    .rst_n_in (stream_rst_req_n),
    .rst_n_out(rst_stream_n)
  );

  // ---------------------------------------------------------------- core
  genasm_core u_genasm_core (
    .clk         (clk_core),
    .rst_n       (rst_core_n),
    .spi_rst_n   (rst_spi_n),
    .spi_sclk    (spi_sclk_c),
    .spi_cs_n    (spi_cs_n_c),
    .spi_mosi    (spi_mosi_c),
    .spi_miso    (spi_miso_c),
    .pll_lock    (pll_lock_c),
    .pll_bypass  (pll_bypass_c),
    .heartbeat   (heartbeat_c),
    .clk_stream  (stream_clk_c),
    .rst_stream_n(rst_stream_n),
    .si_data     (si_data_c),
    .si_valid    (si_valid_c),
    .si_ready    (si_ready_c),
    .so_data     (so_data_c),
    .so_valid    (so_valid_c),
    .so_ready    (so_ready_c)
  );

endmodule
