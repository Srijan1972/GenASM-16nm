// rtl/dc/dc_sram.sv -- the DC-SRAM: 8 x sram_2p_128x64 (TS6, 1R1W; D-001), 1024 x 64 bits.
//
// One write port and one read port, each one word per cycle, on clk_core. A word address is
// {bank[2:0], row[6:0]}. The map of what is stored where is in spec section 8.2: dc_ctrl keeps
// the text of two tasks in the two halves (banks 0-3 and 4-7), so a write and a read never meet
// in one macro. Reading and writing the same word in the same cycle is not allowed
// (sram_2p_128x64.sv).
//
// Timing (spec sections 7 and 8.2; TS6 CLK->Q about 0.42 ns at SS, min period 0.73 ns):
//   * every macro input comes straight from a register (the per-bank enables are decoded in
//     front of their registers, not behind them);
//   * every macro's Q is registered every cycle with no logic in front (q_q), and the bank of
//     the read is selected one cycle later.
//   Write: we/waddr/wdata at cycle c, the macro writes at the edge that ends cycle c+1.
//   Read:  re/raddr/rtag_in at cycle c, rdata/rvalid/rtag valid in cycle c+3. rtag_in is carried
//          along so that the core can tell dc_ctrl's reads from the SPI debug reads (spec 3.2).
//
// Reset: the input registers clear asynchronously (D-002), so a reset during an access can
// corrupt the macro (spec section 6.2): the contents are undefined after any reset.
//
// Hierarchy names for the floorplan: u_bank0 .. u_bank7, each with the macro u_mem
// (u_genasm_core/u_dc_sram/u_bank<b>/u_mem). They are written out instead of a generate loop so
// that the instance names have no brackets (Innovus IMPFP-7695, results/m0/summary.md).

module dc_sram
  import genasm_pkg::*;
(
  input  logic             clk,
  input  logic             rst_n,   // asynchronous, active low
  // write port
  input  logic             we,
  input  logic [DC_AW-1:0] waddr,
  input  bv_t              wdata,
  // read port
  input  logic             re,
  input  logic [DC_AW-1:0] raddr,
  input  logic             rtag_in, // carried with the read
  output logic             rvalid,  // 3 cycles after re
  output logic             rtag,
  output bv_t              rdata
);

  localparam int BW = DC_AW - SRAM_AW;  // bank bits

  // ---------------------------------------------------------------- macro input registers
  logic [DC_BANKS-1:0]  we_q, re_q;
  logic [SRAM_AW-1:0]   waddr_q, raddr_q;
  bv_t                  wdata_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      we_q    <= '0;
      re_q    <= '0;
      waddr_q <= '0;
      raddr_q <= '0;
      wdata_q <= '0;
    end else begin
      for (int b = 0; b < DC_BANKS; b++) begin
        we_q[b] <= we && (waddr[DC_AW-1:SRAM_AW] == BW'(b));
        re_q[b] <= re && (raddr[DC_AW-1:SRAM_AW] == BW'(b));
      end
      if (we) begin
        waddr_q <= waddr[SRAM_AW-1:0];
        wdata_q <= wdata;
      end
      if (re) raddr_q <= raddr[SRAM_AW-1:0];
    end
  end

  // ---------------------------------------------------------------- the macros
  bv_t q [DC_BANKS];

  sram_2p_128x64 u_bank0 (.clk(clk), .we(we_q[0]), .waddr(waddr_q), .wdata(wdata_q), .wmask('1),
                          .re(re_q[0]), .raddr(raddr_q), .rdata(q[0]));
  sram_2p_128x64 u_bank1 (.clk(clk), .we(we_q[1]), .waddr(waddr_q), .wdata(wdata_q), .wmask('1),
                          .re(re_q[1]), .raddr(raddr_q), .rdata(q[1]));
  sram_2p_128x64 u_bank2 (.clk(clk), .we(we_q[2]), .waddr(waddr_q), .wdata(wdata_q), .wmask('1),
                          .re(re_q[2]), .raddr(raddr_q), .rdata(q[2]));
  sram_2p_128x64 u_bank3 (.clk(clk), .we(we_q[3]), .waddr(waddr_q), .wdata(wdata_q), .wmask('1),
                          .re(re_q[3]), .raddr(raddr_q), .rdata(q[3]));
  sram_2p_128x64 u_bank4 (.clk(clk), .we(we_q[4]), .waddr(waddr_q), .wdata(wdata_q), .wmask('1),
                          .re(re_q[4]), .raddr(raddr_q), .rdata(q[4]));
  sram_2p_128x64 u_bank5 (.clk(clk), .we(we_q[5]), .waddr(waddr_q), .wdata(wdata_q), .wmask('1),
                          .re(re_q[5]), .raddr(raddr_q), .rdata(q[5]));
  sram_2p_128x64 u_bank6 (.clk(clk), .we(we_q[6]), .waddr(waddr_q), .wdata(wdata_q), .wmask('1),
                          .re(re_q[6]), .raddr(raddr_q), .rdata(q[6]));
  sram_2p_128x64 u_bank7 (.clk(clk), .we(we_q[7]), .waddr(waddr_q), .wdata(wdata_q), .wmask('1),
                          .re(re_q[7]), .raddr(raddr_q), .rdata(q[7]));

  // ---------------------------------------------------------------- read data
  // Read in flight: cycle c+1 the macro inputs (re_q), c+2 the macro output Q, c+3 q_q.
  logic          rv_q1, rv_q2, rv_q3;
  logic          rt_q1, rt_q2, rt_q3;
  logic [BW-1:0] rb_q1, rb_q2, rb_q3;
  bv_t           q_q [DC_BANKS];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rv_q1 <= 1'b0;
      rv_q2 <= 1'b0;
      rv_q3 <= 1'b0;
      rt_q1 <= 1'b0;
      rt_q2 <= 1'b0;
      rt_q3 <= 1'b0;
      rb_q1 <= '0;
      rb_q2 <= '0;
      rb_q3 <= '0;
    end else begin
      rv_q1 <= re;
      rv_q2 <= rv_q1;
      rv_q3 <= rv_q2;
      rt_q1 <= rtag_in;
      rt_q2 <= rt_q1;
      rt_q3 <= rt_q2;
      rb_q1 <= raddr[DC_AW-1:SRAM_AW];
      rb_q2 <= rb_q1;
      rb_q3 <= rb_q2;
    end
  end

  always_ff @(posedge clk) begin
    for (int b = 0; b < DC_BANKS; b++) q_q[b] <= q[b];
  end

  assign rvalid = rv_q3;
  assign rtag   = rt_q3;
  assign rdata  = q_q[rb_q3];

endmodule
