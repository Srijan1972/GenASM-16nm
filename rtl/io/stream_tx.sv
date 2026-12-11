// rtl/io/stream_tx.sv -- output stream: result records (clk_core) -> async FIFO -> pads (clk_stream).
//
// Format: docs/spec/spec.md section 4.3 (D-013). Each result becomes a 4-byte record, sent in
// this order: MAGIC (8'h5A), TAG, STATUS, ED. Records leave in the order of the tasks.
//
// Core side: res_valid/res_ready, one record at a time; the serializer pushes one byte per cycle
// into the FIFO while it has room.
// Stream side: so_valid/so_data come straight from registers on clk_stream; a byte moves when
// so_valid and so_ready are both 1 at a rising clk_stream edge. so_ready may stay 0 for as long
// as the host likes: the FIFO fills, then the serializer, then dc_ctrl waits.
//
// CDC: rtl/common/async_fifo.sv. Its storage (fifo_mem, written on clk_core) is read on
// clk_stream into so_data_q only after its write pointer is synchronized; the SDC bounds the
// fifo_mem -> clk_stream paths with set_max_delay (spec section 6.3).

module stream_tx
  import genasm_pkg::*;
#(
  parameter int DEPTH = TX_FIFO_DEPTH
) (
  // core side (clk_core)
  input  logic                clk,
  input  logic                rst_n,       // asynchronous, active low
  input  logic                res_valid,
  output logic                res_ready,
  input  logic [7:0]          res_tag,
  input  res_status_t         res_status,
  input  logic [7:0]          res_ed,
  output logic                busy,        // a record is being pushed into the FIFO
  // stream side (clk_stream), to the pads
  input  logic                clk_s,
  input  logic                rst_s_n,     // asynchronous, active low
  output logic [STREAM_W-1:0] so_data,
  output logic                so_valid,
  input  logic                so_ready
);

  localparam logic [7:0] MAGIC = 8'(STREAM_OUT_MAGIC);

  // ================================================================ serializer (clk_core)
  logic [31:0] rec_q;  // bytes still to push, next in bits 7:0
  logic [2:0]  cnt_q;  // how many (0 .. 4)
  logic        wfull, push;

  assign res_ready = (cnt_q == '0);
  assign push      = (cnt_q != '0) && !wfull;
  assign busy      = (cnt_q != '0);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rec_q <= '0;
      cnt_q <= '0;
    end else if (res_valid && res_ready) begin
      rec_q <= {res_ed, 6'b0, res_status, res_tag, MAGIC};
      cnt_q <= 3'(STREAM_RES_BYTES);
    end else if (push) begin
      rec_q <= rec_q >> 8;
      cnt_q <= cnt_q - 1'b1;
    end
  end

  // ================================================================ FIFO
  logic                rempty, pop;
  logic [STREAM_W-1:0] rdata;

  async_fifo #(
    .WIDTH(STREAM_W),
    .DEPTH(DEPTH)
  ) u_fifo (
    .wclk  (clk),
    .wrst_n(rst_n),
    .wput  (push),
    .wdata (rec_q[7:0]),
    .wfull (wfull),
    .rclk  (clk_s),
    .rrst_n(rst_s_n),
    .rget  (pop),
    .rdata (rdata),
    .rempty(rempty)
  );

  // ================================================================ output register (clk_stream)
  logic                so_valid_q;
  logic [STREAM_W-1:0] so_data_q;

  assign pop = !rempty && (!so_valid_q || so_ready);

  always_ff @(posedge clk_s or negedge rst_s_n) begin
    if (!rst_s_n) begin
      so_valid_q <= 1'b0;
      so_data_q  <= '0;
    end else if (pop) begin
      so_valid_q <= 1'b1;
      so_data_q  <= rdata;
    end else if (so_ready) begin
      so_valid_q <= 1'b0;
    end
  end

  assign so_valid = so_valid_q;
  assign so_data  = so_data_q;

endmodule
