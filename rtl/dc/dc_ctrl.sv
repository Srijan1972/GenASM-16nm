// rtl/dc/dc_ctrl.sv -- GenASM-DC controller: loads tasks into the DC-SRAM, runs the array, and
// hands each task's result to the output stream (spec sections 4 and 8).
//
// Two task slots (ping-pong, spec section 8.2). Slot s owns DC-SRAM half s (banks 4s .. 4s+3,
// word addresses {s, w[8:0]}) for its text, and registers for its header and pattern bitmasks.
//
// Loader (tokens from stream_rx, one per cycle). Fills slot ls:
//   TOK_HDR  waits until slot ls is free; stores tag, mode, k, m, n; sets the four bitmasks to
//            all ones. A rejected header (hdr_bad; stream_rx has skipped its payload) marks the
//            slot full at once, to be answered with RES_REJECT in order.
//   TOK_PAT  pattern base j (j = 0 .. m-1) clears bit m-1-j of PM[base] (dump_format 3: the last
//            pattern base is bit 0). Bits m .. 63 stay 1, as in upstream.
//   TOK_TXT  text base i goes to bits 2(i%32)+1 : 2(i%32) of text word i/32; a word is written
//            to the DC-SRAM when it is full or the text ends.
//   After the last text base the slot is full and the loader moves to the other slot.
//
// Runner. Takes the full slots in order (rs):
//   * levels: dmax = min(k, m-1). Level m always hits (spec section 8.1, the level-m rule), so
//     levels 0 .. dmax decide the result and at most PAT_MAX = 64 levels are ever needed.
//   * streams the text through the array from i = n-1 down to 0, one token per cycle, with the
//     bitmask PM[text[i]]. Text words are read one ahead (DC-SRAM read latency 3 cycles); a
//     bubble only follows a first word that holds fewer than 4 bases.
//   * frees the slot after the last token (the loader may refill it while the array drains),
//     then waits for the array's result:
//        found at level d            -> RES_HIT,  ED = d
//        not found, k >= m           -> RES_HIT,  ED = m
//        not found, k <  m           -> RES_MISS, ED = 8'hFF
//   * one task is in the array at a time.
//   With NUM_PE < PAT_MAX (P&R experiments only) dmax is clamped to NUM_PE - 1, and a task that
//   needed more levels and did not hit within them gets RES_LIMIT.
//
// last_cycles: core cycles from the start of a run to its result (spec section 3.2, LAST_CYCLES).

module dc_ctrl
  import genasm_pkg::*;
#(
  parameter int NUM_PE = genasm_pkg::NUM_PE,
  parameter int D_W    = $clog2(NUM_PE),   // the array's level width (one pass)
  parameter int MSB_W  = $clog2(WORD)
) (
  input  logic             clk,
  input  logic             rst_n,        // asynchronous, active low
  // tokens from stream_rx
  input  logic             tok_valid,
  output logic             tok_ready,
  input  tok_kind_t        tok_kind,
  input  logic [1:0]       tok_base,
  input  logic             tok_last,
  input  logic [7:0]       hdr_tag,
  input  logic             hdr_mode,
  input  logic [7:0]       hdr_k,
  input  logic [6:0]       hdr_m,        // 1 .. 64 unless hdr_bad
  input  logic [14:0]      hdr_n,        // 1 .. TEXT_MAX unless hdr_bad
  input  logic             hdr_bad,
  // DC-SRAM
  output logic             sram_we,
  output logic [DC_AW-1:0] sram_waddr,
  output bv_t              sram_wdata,
  output logic             sram_re,
  output logic [DC_AW-1:0] sram_raddr,
  input  logic             sram_rvalid,
  input  bv_t              sram_rdata,
  // DC array: PE 0 input, and the array's result
  output logic             a_valid,
  output logic             a_first,
  output logic             a_last,
  output logic             a_mode,
  output logic [D_W-1:0]   a_dmax,
  output logic [MSB_W-1:0] a_msb,
  output bv_t              a_pm,
  input  logic             a_res_valid,
  input  logic             a_res_found,
  input  logic [D_W-1:0]   a_res_ed,
  // results, to stream_tx
  output logic             res_valid,
  input  logic             res_ready,
  output logic [7:0]       res_tag,
  output res_status_t      res_status,
  output logic [7:0]       res_ed,
  // status
  output logic [1:0]       slot_full,
  output logic             dc_busy,      // the runner has a task (running, draining or result)
  output logic             ev_done,      // one cycle per result handed to stream_tx
  output logic [31:0]      last_cycles
);

  localparam int WIDX_W = 9;   // text word index within a half: TEXT_MAX / 32 = 512 words
  localparam int TI_W   = 14;  // text index: 0 .. TEXT_MAX-1

`ifndef SYNTHESIS
  initial begin
    if (TEXT_MAX > (1 << (WIDX_W + 5)))
      $fatal(1, "dc_ctrl: TEXT_MAX = %0d does not fit one DC-SRAM half", TEXT_MAX);
    if (NUM_PE < PAT_MAX)
      $info("dc_ctrl %m: NUM_PE = %0d < PAT_MAX = %0d: tasks needing more levels report RES_LIMIT",
            NUM_PE, PAT_MAX);
  end
`endif

  // ================================================================ slots
  logic [1:0]  s_full_q;
  logic [1:0]  s_bad_q;
  logic [1:0]  s_mode_q;
  logic [7:0]  s_tag_q [2];
  logic [7:0]  s_k_q   [2];
  logic [6:0]  s_m_q   [2];
  logic [14:0] s_n_q   [2];
  bv_t         pm_q    [2][4];   // [slot][base]

  logic set_full, clr_full;      // loader marks slot ls full / runner frees slot rs
  logic ls_q, rs_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s_full_q <= '0;
    end else begin
      if (set_full) s_full_q[ls_q] <= 1'b1;
      if (clr_full) s_full_q[rs_q] <= 1'b0;
    end
  end

  assign slot_full = s_full_q;

  // ================================================================ loader
  typedef enum logic [1:0] {L_HDR, L_PAT, L_TXT} lstate_t;

  lstate_t           lstate_q;
  logic [5:0]        pbit_q;     // bit of the next pattern base
  bv_t               tword_q;    // text word being assembled
  logic [4:0]        tpos_q;     // position of the next text base in it
  logic [WIDX_W-1:0] twidx_q;    // its word index

  logic tok_fire;
  assign tok_ready = (lstate_q == L_HDR) ? (tok_kind == TOK_HDR) && !s_full_q[ls_q] : 1'b1;
  assign tok_fire  = tok_valid && tok_ready;

  bv_t tword_n;
  always_comb begin
    tword_n = tword_q;
    tword_n[2 * tpos_q +: 2] = tok_base;
  end

  logic word_done;
  assign word_done  = tok_fire && (tok_kind == TOK_TXT) && ((tpos_q == 5'd31) || tok_last);
  assign sram_we    = word_done;
  assign sram_waddr = {ls_q, twidx_q};
  assign sram_wdata = tword_n;

  assign set_full = tok_fire && (((tok_kind == TOK_HDR) && hdr_bad) || ((tok_kind == TOK_TXT) && tok_last));

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      lstate_q <= L_HDR;
      ls_q     <= 1'b0;
      pbit_q   <= '0;
      tpos_q   <= '0;
      twidx_q  <= '0;
    end else if (tok_fire) begin
      unique case (tok_kind)
        TOK_HDR: begin
          pbit_q  <= 6'(hdr_m - 1'b1);
          tpos_q  <= '0;
          twidx_q <= '0;
          if (hdr_bad) ls_q <= ~ls_q;
          else         lstate_q <= L_PAT;
        end
        TOK_PAT: begin
          pbit_q <= pbit_q - 1'b1;
          if (tok_last) lstate_q <= L_TXT;
        end
        TOK_TXT: begin
          tpos_q <= tpos_q + 1'b1;  // wraps to 0 after 31
          if (word_done) twidx_q <= twidx_q + 1'b1;
          if (tok_last) begin
            lstate_q <= L_HDR;
            ls_q     <= ~ls_q;
          end
        end
        default: ;
      endcase
    end
  end

  // Slot contents: no reset, loaded before use.
  always_ff @(posedge clk) begin
    if (tok_fire) begin
      unique case (tok_kind)
        TOK_HDR: begin
          s_bad_q[ls_q]  <= hdr_bad;
          s_mode_q[ls_q] <= hdr_mode;
          s_tag_q[ls_q]  <= hdr_tag;
          s_k_q[ls_q]    <= hdr_k;
          s_m_q[ls_q]    <= hdr_m;
          s_n_q[ls_q]    <= hdr_n;
          for (int b = 0; b < 4; b++) pm_q[ls_q][b] <= '1;
        end
        TOK_PAT: pm_q[ls_q][tok_base][pbit_q] <= 1'b0;
        TOK_TXT: tword_q <= tword_n;
        default: ;
      endcase
    end
  end

  // ================================================================ runner
  typedef enum logic [1:0] {R_IDLE, R_RUN, R_DRAIN, R_RES} rstate_t;

  rstate_t           rstate_q;
  logic              run_q;        // rstate_q == R_RUN, as one register (timing: fanout)
  logic [TI_W-1:0]   i_q;          // text index of the next token
  logic              w0_q;         // i_q[4:0] == 0: the next token ends its text word
  logic              first_q;      // the next token is the first
  logic [WIDX_W-1:0] rd_widx_q;    // next text word to read
  logic              rd_more_q;    // words left to read
  logic              rd_pend_q;    // one read in flight
  bv_t               cur_q, nxt_q; // current text word, the one after it
  logic              cur_v_q, nxt_v_q;

  logic [7:0]        r_tag_q, r_k_q;
  logic [6:0]        r_m_q;
  logic              r_mode_q, r_limit_q;
  logic [D_W-1:0]    r_dmax_q;
  logic [31:0]       cyc_q;

  logic [7:0]        res_tag_q, res_ed_q;
  res_status_t       res_status_q;
  logic [31:0]       last_cycles_q;

  // Start of a run (registered slot fields of slot rs).
  logic       start;
  logic [6:0] want_dmax;  // min(k, m-1)
  assign start     = (rstate_q == R_IDLE) && s_full_q[rs_q];
  assign want_dmax = (s_k_q[rs_q] < 8'(s_m_q[rs_q])) ? 7'(s_k_q[rs_q]) : 7'(s_m_q[rs_q] - 1'b1);

  // Text word reads: at most two words buffered or in flight.
  logic issue;
  assign issue      = run_q && rd_more_q && !rd_pend_q && !(cur_v_q && nxt_v_q);
  assign sram_re    = issue;
  assign sram_raddr = {rs_q, rd_widx_q};

  // Tokens.
  logic       emit, pop, emit_last;
  logic [1:0] base;
  assign emit      = run_q && cur_v_q;
  assign base      = cur_q[2 * i_q[4:0] +: 2];
  assign pop       = emit && w0_q;
  assign emit_last = emit && (i_q == '0);

  assign clr_full = (start && s_bad_q[rs_q]) || emit_last;

  // Word buffer: the current word is used up at `pop`; arriving data fills the first free place.
  // sram_rvalid only comes for the runner's own reads, so only while it runs.
  logic take_nxt, rd_to_cur, rd_to_nxt;
  assign take_nxt  = pop && nxt_v_q;                                // cur <- nxt
  assign rd_to_cur = sram_rvalid && (!cur_v_q || (pop && !nxt_v_q)); // cur <- rdata
  assign rd_to_nxt = sram_rvalid && !rd_to_cur;                    // nxt <- rdata

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rstate_q  <= R_IDLE;
      run_q     <= 1'b0;
      rs_q      <= 1'b0;
      rd_more_q <= 1'b0;
      rd_pend_q <= 1'b0;
      cur_v_q   <= 1'b0;
      nxt_v_q   <= 1'b0;
      cyc_q     <= '0;
    end else begin
      if (rstate_q != R_IDLE) cyc_q <= cyc_q + 1'b1;

      unique case (rstate_q)
        R_IDLE: begin
          cyc_q <= 32'd1;
          if (start) begin
            if (s_bad_q[rs_q]) begin
              rs_q     <= ~rs_q;
              rstate_q <= R_RES;
            end else begin
              rd_more_q <= 1'b1;
              rd_pend_q <= 1'b0;
              cur_v_q   <= 1'b0;
              nxt_v_q   <= 1'b0;
              rstate_q  <= R_RUN;
              run_q     <= 1'b1;
            end
          end
        end

        R_RUN: begin
          cur_v_q <= (cur_v_q && !pop) || take_nxt || rd_to_cur;
          nxt_v_q <= (nxt_v_q && !pop) || rd_to_nxt;

          if (issue) begin
            rd_pend_q <= 1'b1;
            if (rd_widx_q == '0) rd_more_q <= 1'b0;
          end else if (sram_rvalid) begin
            rd_pend_q <= 1'b0;
          end

          if (emit_last) begin
            rs_q     <= ~rs_q;
            rstate_q <= R_DRAIN;
            run_q    <= 1'b0;
          end
        end

        R_DRAIN: begin
          if (a_res_valid) rstate_q <= R_RES;
        end

        R_RES: begin
          if (res_ready) rstate_q <= R_IDLE;
        end
      endcase
    end
  end

  // Datapath registers of the runner (no reset: loaded before use).
  always_ff @(posedge clk) begin
    if (start) begin
      r_tag_q   <= s_tag_q[rs_q];
      r_k_q     <= s_k_q[rs_q];
      r_m_q     <= s_m_q[rs_q];
      r_mode_q  <= s_mode_q[rs_q];
      r_limit_q <= (want_dmax > 7'(NUM_PE - 1));
      r_dmax_q  <= (want_dmax > 7'(NUM_PE - 1)) ? D_W'(NUM_PE - 1) : D_W'(want_dmax);
      i_q       <= TI_W'(s_n_q[rs_q] - 1'b1);
      rd_widx_q <= WIDX_W'((s_n_q[rs_q] - 1'b1) >> 5);
      first_q   <= 1'b1;
    end

    if (issue && rd_widx_q != '0) rd_widx_q <= rd_widx_q - 1'b1;

    if (take_nxt)       cur_q <= nxt_q;
    else if (rd_to_cur) cur_q <= sram_rdata;
    if (rd_to_nxt)      nxt_q <= sram_rdata;

    if (start) begin
      w0_q <= ((s_n_q[rs_q] - 1'b1) & 15'h1F) == '0;
    end else if (emit) begin
      i_q     <= i_q - 1'b1;
      first_q <= 1'b0;
      w0_q    <= (i_q[4:0] == 5'd1);
    end
  end

  // Token register to PE 0: every array input comes from a register.
  logic             a_valid_q;
  logic             a_first_q, a_last_q, a_mode_q;
  logic [D_W-1:0]   a_dmax_q;
  logic [MSB_W-1:0] a_msb_q;
  bv_t              a_pm_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) a_valid_q <= 1'b0;
    else        a_valid_q <= emit;
  end

  always_ff @(posedge clk) begin
    if (emit) begin
      a_first_q <= first_q;
      a_last_q  <= (i_q == '0);
      a_mode_q  <= r_mode_q;
      a_dmax_q  <= r_dmax_q;
      a_msb_q   <= MSB_W'(r_m_q - 1'b1);
      a_pm_q    <= pm_q[rs_q][base];
    end
  end

  assign a_valid = a_valid_q;
  assign a_first = a_first_q;
  assign a_last  = a_last_q;
  assign a_mode  = a_mode_q;
  assign a_dmax  = a_dmax_q;
  assign a_msb   = a_msb_q;
  assign a_pm    = a_pm_q;

  // ================================================================ result
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      res_tag_q     <= '0;
      res_status_q  <= RES_HIT;
      res_ed_q      <= '0;
      last_cycles_q <= '0;
    end else begin
      if (start && s_bad_q[rs_q]) begin
        res_tag_q    <= s_tag_q[rs_q];
        res_status_q <= RES_REJECT;
        res_ed_q     <= 8'hFF;
      end
      if (rstate_q == R_DRAIN && a_res_valid) begin
        res_tag_q     <= r_tag_q;
        last_cycles_q <= cyc_q;
        if (a_res_found) begin
          res_status_q <= RES_HIT;
          res_ed_q     <= 8'(a_res_ed);
        end else if (r_limit_q) begin
          res_status_q <= RES_LIMIT;
          res_ed_q     <= 8'hFF;
        end else if (r_k_q >= 8'(r_m_q)) begin
          res_status_q <= RES_HIT;
          res_ed_q     <= 8'(r_m_q);
        end else begin
          res_status_q <= RES_MISS;
          res_ed_q     <= 8'hFF;
        end
      end
    end
  end

  assign res_valid   = (rstate_q == R_RES);
  assign res_tag     = res_tag_q;
  assign res_status  = res_status_q;
  assign res_ed      = res_ed_q;
  assign dc_busy     = (rstate_q != R_IDLE);
  assign ev_done     = (rstate_q == R_RES) && res_ready;
  assign last_cycles = last_cycles_q;

endmodule
