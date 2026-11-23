// rtl/io/spi_slave.sv -- SPI subordinate (mode 0) with a clock-domain-crossing command interface.
//
// Protocol (decision D-008, docs/spec/spec.md section 3), from the ECE 9433 Lab 2 subordinate:
//   * Mode 0: the host changes mosi while sclk is low and samples miso on the rising edge; this
//     block samples mosi on the rising edge and changes miso after the falling edge.
//   * One transaction = cs_n low for at least 44 sclk cycles. The first 44 mosi bits, MSB first,
//     are the command {op[1:0], addr[9:0], data[31:0]}. op = 2'b10 read, 2'b11 write, anything
//     else is a no-op that still gets a response.
//   * At the same time, miso carries the 44-bit response to the PREVIOUS command:
//     {op, addr, data}, data = read data, or the write data echoed. The first bit is valid as
//     soon as cs_n falls. After reset the response is all zeros (op 2'b00: "no response").
//   * Fewer than 44 bits before cs_n rises: the command is discarded. Bits after the 44th are
//     ignored and miso is 0.
//   * Between the 44th rising sclk edge of one transaction and the falling cs_n of the next, the
//     host must wait for the core to execute: at least 16 core-clock cycles (spec section 3).
//   * A command that arrives while the previous one has not been acknowledged by the core is
//     dropped, so the holding registers never change under the core. The host sees this in the
//     next response, which still echoes the older command.
//
// Clock domains:
//   * sclk domain: bit counters, shift register, holding registers. Reset asynchronously by
//     spi_rst_n; cs_n = 1 asynchronously clears the bit counters (there is no free-running clock
//     to do it synchronously).
//   * clk domain (the core): req_*/rsp_* handshake, the captured command (cap_*), the response
//     register (resp_hold) and its acknowledge toggle.
//   Crossings, all bounded in the SDC:
//     hold_*     -> cap_*                 quasi-static, qualified by the request toggle
//     req toggle -> sync2 (pulse_sync)    the request event
//     ack_tgl    -> sync2 (u_ack_sync)    the acknowledge event
//     resp_hold  -> miso (combinational)  quasi-static: written >= 16 core cycles before it is read
//
// Core-side handshake: req_valid is high for one clk cycle with req_op/addr/wdata valid; those
// stay valid until the core answers with rsp_valid (one cycle, rsp_data = read data or write
// data). The core must answer every request exactly once.

module spi_slave
  import genasm_pkg::*;
(
  // SPI pins (through the pads)
  input  logic                  spi_rst_n,  // asynchronous, active low
  input  logic                  sclk,
  input  logic                  cs_n,
  input  logic                  mosi,
  output logic                  miso,
  // core side
  input  logic                  clk,
  input  logic                  rst_n,      // core reset: asynchronous assert, synchronous deassert
  output logic                  req_valid,
  output logic [SPI_OP_W-1:0]   req_op,
  output logic [SPI_ADDR_W-1:0] req_addr,
  output logic [SPI_DATA_W-1:0] req_wdata,
  input  logic                  rsp_valid,
  input  logic [SPI_DATA_W-1:0] rsp_data
);

  localparam int CNT_W = $clog2(SPI_MSG_W + 1);
  localparam logic [CNT_W-1:0] LAST = CNT_W'(SPI_MSG_W - 1);
  localparam logic [CNT_W-1:0] DONE = CNT_W'(SPI_MSG_W);

  // ================================================================ sclk domain

  logic spi_clr_n;  // 0 = no transaction: clear the bit counters
  assign spi_clr_n = spi_rst_n & ~cs_n;

  // ---------------------------------------------------------------- receive (rising edge)
  logic [CNT_W-1:0]     rx_cnt;    // bits received in this transaction, saturates at 44
  logic [SPI_MSG_W-2:0] rx_shift;  // the first 43 bits, MSB first

  always_ff @(posedge sclk or negedge spi_clr_n) begin
    if (!spi_clr_n)        rx_cnt <= '0;
    else if (rx_cnt != DONE) rx_cnt <= rx_cnt + 1'b1;
  end

  always_ff @(posedge sclk) begin
    if (rx_cnt < LAST) rx_shift <= {rx_shift[SPI_MSG_W-3:0], mosi};
  end

  // ---------------------------------------------------------------- command hand-off
  logic ack_s;     // core's acknowledge toggle, synchronized to sclk
  logic req_tgl;   // request toggle (pulse_sync source side)
  logic cmd_fire;  // this rising edge takes bit 44 of a command the core can accept

  assign cmd_fire = (rx_cnt == LAST) && (ack_s == req_tgl);

  logic [SPI_OP_W-1:0]   hold_op;
  logic [SPI_ADDR_W-1:0] hold_addr;
  logic [SPI_DATA_W-1:0] hold_data;

  always_ff @(posedge sclk or negedge spi_rst_n) begin
    if (!spi_rst_n) begin
      hold_op   <= '0;
      hold_addr <= '0;
      hold_data <= '0;
    end else if (cmd_fire) begin
      {hold_op, hold_addr, hold_data} <= {rx_shift, mosi};
    end
  end

  // ---------------------------------------------------------------- transmit (falling edge)
  // tx_idx = bits received so far, taken at each falling edge, so miso moves to the next bit
  // half a cycle after the host sampled the current one. A falling edge before the first rising
  // edge leaves tx_idx at 0, so the first bit cannot be skipped.
  logic [CNT_W-1:0]     tx_idx;
  logic [SPI_MSG_W-1:0] resp_hold;  // clk domain, see below

  always_ff @(negedge sclk or negedge spi_clr_n) begin
    if (!spi_clr_n) tx_idx <= '0;
    else            tx_idx <= rx_cnt;
  end

  logic miso_bit;
  always_comb begin
    miso_bit = 1'b0;
    for (int b = 0; b < SPI_MSG_W; b++)
      if (tx_idx == CNT_W'(SPI_MSG_W - 1 - b)) miso_bit = resp_hold[b];
  end

  assign miso = ~cs_n & miso_bit;

  // ================================================================ crossings

  logic req_pulse;  // clk domain: one cycle per accepted command
  logic ack_tgl;    // clk domain: flips when resp_hold is written

  pulse_sync u_req_sync (
    .src_clk  (sclk),
    .src_rst_n(spi_rst_n),
    .src_pulse(cmd_fire),
    .src_tgl  (req_tgl),
    .dst_clk  (clk),
    .dst_rst_n(rst_n),
    .dst_pulse(req_pulse)
  );

  sync2 #(.WIDTH(1)) u_ack_sync (
    .clk  (sclk),
    .rst_n(spi_rst_n),
    .d    (ack_tgl),
    .q    (ack_s)
  );

  // ================================================================ clk domain

  logic [SPI_OP_W-1:0]   cap_op;
  logic [SPI_ADDR_W-1:0] cap_addr;
  logic [SPI_DATA_W-1:0] cap_data;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      req_valid <= 1'b0;
      cap_op    <= '0;
      cap_addr  <= '0;
      cap_data  <= '0;
    end else begin
      req_valid <= req_pulse;
      if (req_pulse) {cap_op, cap_addr, cap_data} <= {hold_op, hold_addr, hold_data};
    end
  end

  assign req_op    = cap_op;
  assign req_addr  = cap_addr;
  assign req_wdata = cap_data;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      resp_hold <= '0;
      ack_tgl   <= 1'b0;
    end else if (rsp_valid) begin
      resp_hold <= {cap_op, cap_addr, rsp_data};
      ack_tgl   <= ~ack_tgl;
    end
  end

endmodule
