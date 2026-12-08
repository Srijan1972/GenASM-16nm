// rtl/pc/fp_study_top.sv -- placeholder netlist for the M1/M2 macro floorplan study (task H-9).
//
// Not a real design: it has the macro count and rough connectivity of the GenASM chip so that
// Haseeb can try floorplans before the real RTL exists.
//   * N_TILES "PE tiles" (default NUM_PE = 64), each with 3 x sram_sp_128x64 (the TB-SRAMs: M, I,
//     D) and a small register stage. The tiles form a chain, like the systolic DC array; with
//     WRAP = 1 (default) the chain closes into a ring, tile N_TILES-1 -> tile 0, like the
//     linear cyclic DC array (PE x handles d = x mod NUM_PE), so the floorplan study sees the
//     wrap link.
//   * N_DC_BANKS x sram_2p_128x64 (the DC-SRAM banks, default 8), fed from the end of the chain.
//   * clk_rst_gen: the PLL, the bypass clock mux and the core reset synchronizer.
// Every SRAM input comes from a flop and every SRAM output is registered, as the real design
// will do, so the SRAM paths are representative. All outputs are XOR-folded into `so`, so that
// Genus keeps every macro. No pads.
//
// 64 tiles: 192 TS1 + 8 TS6 macros + 1 PLL. Lower N_TILES for quick runs.

module fp_study_top
  import genasm_pkg::*;
#(
  parameter int N_TILES    = NUM_PE,
  parameter int N_DC_BANKS = 8,
  parameter bit WRAP       = 1'b1
) (
  input  logic       ref_clk,
  input  logic       rst_n,
  input  logic       pll_bypass,
  input  logic       pll_pd,
  input  logic       si,        // serial input: seeds the register chain
  output logic [7:0] so,        // XOR-fold of the chain end and the DC banks
  output logic       pll_lock
);

  logic clk, rst_core_n, rst_spi_n_unused;

  clk_rst_gen u_clk_rst_gen (
    .ref_clk   (ref_clk),
    .rst_n     (rst_n),
    .pll_bypass(pll_bypass),
    .pll_pd    (pll_pd),
    .pll_lock  (pll_lock),
    .clk_core  (clk),
    .rst_core_n(rst_core_n),
    .rst_spi_n (rst_spi_n_unused)
  );

  // ---------------------------------------------------------------- seed shift register
  logic [63:0] seed_q;

  always_ff @(posedge clk) begin
    if (!rst_core_n) seed_q <= '0;
    else             seed_q <= {seed_q[62:0], si};
  end

  // ---------------------------------------------------------------- PE tiles
  logic [63:0] chain [N_TILES + 1];
  // WRAP: tile 0 also takes the last tile's output (the PE63 -> PE0 link of the cyclic array).
  assign chain[0] = WRAP ? (seed_q ^ chain[N_TILES]) : seed_q;

  for (genvar t = 0; t < N_TILES; t++) begin : g_tile
    fp_study_tile u_tile (
      .clk      (clk),
      .rst_n    (rst_core_n),
      .chain_in (chain[t]),
      .chain_out(chain[t + 1])
    );
  end

  // ---------------------------------------------------------------- DC-SRAM banks
  logic [63:0] bank [N_DC_BANKS + 1];
  assign bank[0] = chain[N_TILES];

  for (genvar b = 0; b < N_DC_BANKS; b++) begin : g_bank
    logic        we_q, re_q;
    logic [6:0]  waddr_q, raddr_q;
    logic [63:0] wdata_q, wmask_q, rdata, rdata_q, out_q;

    always_ff @(posedge clk) begin
      if (!rst_core_n) begin
        we_q <= 1'b0;
        re_q <= 1'b0;
      end else begin
        we_q <= bank[b][0];
        re_q <= bank[b][1];
      end
      waddr_q <= bank[b][8:2];
      raddr_q <= bank[b][15:9];
      wdata_q <= bank[b];
      wmask_q <= {bank[b][31:0], bank[b][63:32]};
      rdata_q <= rdata;
      out_q   <= bank[b] ^ rdata_q;
    end

    sram_2p_128x64 u_dc_sram (
      .clk  (clk),
      .we   (we_q),
      .waddr(waddr_q),
      .wdata(wdata_q),
      .wmask(wmask_q),
      .re   (re_q),
      .raddr(raddr_q),
      .rdata(rdata)
    );

    assign bank[b + 1] = out_q;
  end

  // ---------------------------------------------------------------- outputs
  logic [7:0] so_q;

  always_ff @(posedge clk) begin
    logic [7:0] fold;
    fold = '0;
    for (int i = 0; i < 8; i++) fold ^= bank[N_DC_BANKS][8*i +: 8];
    so_q <= fold;
  end

  assign so = so_q;

endmodule


// One placeholder PE tile: a register stage and three single-port SRAMs (M, I, D).
module fp_study_tile (
  input  logic        clk,
  input  logic        rst_n,      // synchronous use only
  input  logic [63:0] chain_in,
  output logic [63:0] chain_out
);

  logic [63:0] in_q, out_q;
  wire  [63:0] rdata_q [3];  // registered read data of each macro

  always_ff @(posedge clk) in_q <= chain_in;

  for (genvar m = 0; m < 3; m++) begin : g_mem
    logic        ce_q, we_q;
    logic [6:0]  addr_q;
    logic [63:0] wdata_q, wmask_q, rdata, rd_q;

    always_ff @(posedge clk) begin
      if (!rst_n) begin
        ce_q <= 1'b0;
        we_q <= 1'b0;
      end else begin
        ce_q <= in_q[m];
        we_q <= in_q[3 + m];
      end
      addr_q     <= in_q[8 + 7*m +: 7];
      wdata_q    <= in_q ^ {16{4'(m)}};
      wmask_q    <= {in_q[62:0], in_q[63]};
      rd_q       <= rdata;
    end

    assign rdata_q[m] = rd_q;

    sram_sp_128x64 u_sram (
      .clk  (clk),
      .ce   (ce_q),
      .we   (we_q),
      .addr (addr_q),
      .wdata(wdata_q),
      .wmask(wmask_q),
      .rdata(rdata)
    );
  end

  always_ff @(posedge clk) out_q <= in_q ^ rdata_q[0] ^ rdata_q[1] ^ rdata_q[2];

  assign chain_out = out_q;

endmodule
