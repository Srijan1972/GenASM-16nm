// rtl/io/stream_rx.sv -- input stream: pads (clk_stream) -> async FIFO -> task parser (clk_core).
//
// Stream format: docs/spec/spec.md section 4 (D-013). Bytes arrive with si_valid/si_ready on
// clk_stream; a byte moves when both are 1 at a rising clk_stream edge. si_ready is the FIFO's
// "not full", and 0 while the stream domain is in reset.
//
// The parser (clk_core) reads the FIFO and turns each task into tokens for dc_ctrl:
//   1. Header, 8 bytes: MAGIC (8'hA5), TAG, FLAGS, K, M_LO, M_HI, N_LO, N_HI. A byte that is not
//      MAGIC where a header must start is dropped and counted (ev_drop), so the parser finds the
//      next MAGIC after a host error. One TOK_HDR token carries the fields.
//      A header with m = 0, m > PAT_MAX, n = 0, n > TEXT_MAX or a reserved FLAGS bit set is
//      rejected (hdr_bad, ev_reject): its payload, ceil(m/4) + ceil(n/4) bytes, is read and
//      dropped here, and dc_ctrl answers it with RES_REJECT.
//   2. Pattern, ceil(m/4) bytes: m TOK_PAT tokens, first base first (tok_last on base m-1).
//   3. Text, ceil(n/4) bytes: n TOK_TXT tokens, first base first (tok_last on base n-1).
//   Bases are packed 4 per byte, the first in bits 1:0 (A=0, C=1, G=2, T=3). Bits of the last
//   byte after the last base are ignored. Pattern and text each start on a new byte.
// With `hold` = 1 (CTRL bit 0) the parser does not start a new header; a task it has started is
// finished. The FIFO then fills and si_ready goes to 0.
//
// CDC: rtl/common/async_fifo.sv. Its storage (fifo_mem, written on clk_stream) is read here on
// clk_core only after its write pointer is synchronized; the SDC bounds the fifo_mem -> clk_core
// paths with set_max_delay (spec section 6.3).
//
// Resets: rst_s_n (clk_stream domain) and rst_n (clk_core domain) must be asserted together
// (async_fifo); genasm_top derives both from the same request (spec section 6.2).

module stream_rx
  import genasm_pkg::*;
#(
  parameter int DEPTH = RX_FIFO_DEPTH
) (
  // stream side (clk_stream), from the pads
  input  logic                clk_s,
  input  logic                rst_s_n,     // asynchronous, active low
  input  logic [STREAM_W-1:0] si_data,
  input  logic                si_valid,
  output logic                si_ready,
  // core side (clk_core)
  input  logic                clk,
  input  logic                rst_n,       // asynchronous, active low
  input  logic                hold,        // do not start a new task
  output logic                tok_valid,
  input  logic                tok_ready,
  output tok_kind_t           tok_kind,
  output logic [1:0]          tok_base,
  output logic                tok_last,
  output logic [7:0]          hdr_tag,
  output logic                hdr_mode,
  output logic [7:0]          hdr_k,
  output logic [6:0]          hdr_m,
  output logic [14:0]         hdr_n,
  output logic                hdr_bad,
  output logic                ev_drop,     // one cycle per byte dropped while looking for MAGIC
  output logic                ev_task,     // one cycle per header handed to dc_ctrl
  output logic                ev_reject,   // the same, for a rejected header
  output logic                busy         // inside a task (header started, payload not done)
);

  localparam logic [7:0] MAGIC = 8'(STREAM_IN_MAGIC);

  // ================================================================ FIFO
  logic                wfull, rempty, rget;
  logic [STREAM_W-1:0] byte_in;

  assign si_ready = rst_s_n & ~wfull;

  async_fifo #(
    .WIDTH(STREAM_W),
    .DEPTH(DEPTH)
  ) u_fifo (
    .wclk  (clk_s),
    .wrst_n(rst_s_n),
    .wput  (si_valid & si_ready),
    .wdata (si_data),
    .wfull (wfull),
    .rclk  (clk),
    .rrst_n(rst_n),
    .rget  (rget),
    .rdata (byte_in),
    .rempty(rempty)
  );

  // ================================================================ parser (clk_core)
  typedef enum logic [2:0] {P_HDR, P_HTOK, P_PAT, P_TXT, P_SKIP} pstate_t;

  pstate_t     state_q;
  logic [2:0]  hidx_q;                 // next header byte
  logic [7:0]  h_tag_q, h_flags_q, h_k_q;
  logic [15:0] h_m_q, h_n_q;
  logic [7:0]  byte_q;                 // bases not yet sent, first in bits 1:0
  logic [2:0]  nb_q;                   // how many (0 .. 4)
  logic [15:0] rem_q;                  // bases left in this section
  logic [15:0] skip_q;                 // bytes left to drop

  // Header check
  logic bad;
  assign bad = (h_m_q == '0) || (h_m_q > 16'(PAT_MAX)) || (h_n_q == '0) || (h_n_q > 16'(TEXT_MAX))
               || (h_flags_q[7:1] != '0);

  logic [16:0] skip_bytes;  // ceil(m/4) + ceil(n/4)
  assign skip_bytes = 17'((17'(h_m_q) + 17'd3) >> 2) + 17'((17'(h_n_q) + 17'd3) >> 2);

  // Tokens
  logic in_payload, fire;
  assign in_payload = (state_q == P_PAT) || (state_q == P_TXT);
  assign tok_valid  = (state_q == P_HTOK) || (in_payload && (nb_q != '0));
  assign tok_kind   = (state_q == P_HTOK) ? TOK_HDR : (state_q == P_PAT) ? TOK_PAT : TOK_TXT;
  assign tok_base   = byte_q[1:0];
  assign tok_last   = in_payload && (rem_q == 16'd1);
  assign fire       = tok_valid && tok_ready;

  assign hdr_tag  = h_tag_q;
  assign hdr_mode = h_flags_q[0];
  assign hdr_k    = h_k_q;
  assign hdr_m    = h_m_q[6:0];
  assign hdr_n    = h_n_q[14:0];
  assign hdr_bad  = bad;

  // FIFO reads
  logic hdr_take, pay_take, skip_take;
  assign hdr_take  = (state_q == P_HDR) && !rempty && ((hidx_q != '0) || !hold);
  // a new byte when none is left, or the last one goes now and the section goes on
  assign pay_take  = in_payload && !rempty
                     && ((nb_q == '0) || (fire && (nb_q == 3'd1) && !tok_last));
  assign skip_take = (state_q == P_SKIP) && !rempty;
  assign rget      = hdr_take || pay_take || skip_take;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q   <= P_HDR;
      hidx_q    <= '0;
      h_tag_q   <= '0;
      h_flags_q <= '0;
      h_k_q     <= '0;
      h_m_q     <= '0;
      h_n_q     <= '0;
      byte_q    <= '0;
      nb_q      <= '0;
      rem_q     <= '0;
      skip_q    <= '0;
    end else begin
      unique case (state_q)
        P_HDR: begin
          if (hdr_take) begin
            unique case (hidx_q)
              3'd0: ;                       // MAGIC (checked below)
              3'd1: h_tag_q        <= byte_in;
              3'd2: h_flags_q      <= byte_in;
              3'd3: h_k_q          <= byte_in;
              3'd4: h_m_q[7:0]     <= byte_in;
              3'd5: h_m_q[15:8]    <= byte_in;
              3'd6: h_n_q[7:0]     <= byte_in;
              3'd7: h_n_q[15:8]    <= byte_in;
            endcase
            if (hidx_q != '0 || byte_in == MAGIC) hidx_q <= hidx_q + 1'b1;  // 7 + 1 wraps to 0
            if (hidx_q == 3'd7) state_q <= P_HTOK;
          end
        end

        P_HTOK: begin
          if (fire) begin
            nb_q <= '0;
            if (bad) begin
              skip_q  <= skip_bytes[15:0];
              state_q <= (skip_bytes == '0) ? P_HDR : P_SKIP;
            end else begin
              rem_q   <= h_m_q;
              state_q <= P_PAT;
            end
          end
        end

        P_PAT, P_TXT: begin
          if (fire) begin
            byte_q <= byte_q >> 2;
            nb_q   <= nb_q - 1'b1;
            rem_q  <= rem_q - 1'b1;
            if (tok_last) begin
              nb_q <= '0;                   // the rest of the byte is padding
              if (state_q == P_PAT) begin
                rem_q   <= h_n_q;
                state_q <= P_TXT;
              end else begin
                state_q <= P_HDR;
              end
            end
          end
          if (pay_take) begin
            byte_q <= byte_in;
            nb_q   <= 3'd4;
          end
        end

        P_SKIP: begin
          if (skip_take) begin
            skip_q <= skip_q - 1'b1;
            if (skip_q == 16'd1) state_q <= P_HDR;
          end
        end

        default: state_q <= P_HDR;
      endcase
    end
  end

  assign ev_drop   = hdr_take && (hidx_q == '0) && (byte_in != MAGIC);
  assign ev_task   = (state_q == P_HTOK) && fire;
  assign ev_reject = ev_task && bad;
  assign busy      = (state_q != P_HDR) || (hidx_q != '0);

endmodule
