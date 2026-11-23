// rtl/pc/pc_core.sv -- M0 pipe-cleaner core: SPI register file, one SRAM, LFSR, fill/checksum.
//
// Everything inside the pads except clock and reset generation. Register map and behavior:
// docs/spec/spec.md section 3.1. Apart from the SPI pins (spi_slave handles the sclk domain
// and the crossings), everything here runs on clk (clk_core, 1 GHz).
//
//   0x000-0x0FF SRAM    RW  128 x 64 SRAM as 256 x 32-bit halves: addr[7:1] = row,
//                           addr[0] = half (0 = bits 31:0, 1 = bits 63:32). Ignored while busy
//                           (writes dropped, reads return 0).
//   0x100 ID            RO  32'h4745_4E30 ("GEN0")
//   0x101 SCRATCH       RW  reset 0
//   0x102 LFSR          RO  bits 31:0 of the LFSR when the read executes
//   0x103 STATUS        RO  0 pll_lock (synchronized), 1 bypass (synchronized), 2 busy, 3 done
//   0x104 CTRL          RW  0 lfsr_en; 1 fill; 2 checksum; 7:4 heartbeat select
//   0x105 CHECKSUM_LO   RO  checksum bits 31:0
//   0x106 CHECKSUM_HI   RO  checksum bits 63:32
//   other addresses: reads return 0, writes are ignored.
//
// CTRL bits 1 and 2 start an operation when written with 1 while not busy (both: fill, then
// checksum). They read back as 1 while that operation is pending or running.
//   fill:     seed the LFSR with {SCRATCH, 32'hFFFF_FFFF}, then write row r = 0..127 with the
//             LFSR value after r steps, one row per cycle.
//   checksum: clear CHECKSUM, read rows 0..127 one per cycle, XOR every row into CHECKSUM.
// done (STATUS bit 3) is set when an operation finishes and cleared when the next one starts.
//
// LFSR: 64-bit Fibonacci, x^64 + x^63 + x^61 + x^60 + 1 (maximal length):
//   next = {lfsr[62:0], lfsr[63] ^ lfsr[62] ^ lfsr[60] ^ lfsr[59]}
// It steps every cycle while CTRL.lfsr_en = 1 or a fill runs. Reset value 64'h1 (synchronous
// reset, D-002: the library has no async-set flops).
//
// heartbeat = bit (4 + CTRL[7:4]) of a free-running counter: f_clk / 2^(5 + CTRL[7:4]),
// 31.25 MHz at 1 GHz after reset (the pads are ~100 MHz class).
//
// SRAM timing (spec section 7): every SRAM input comes straight from a flop (sram_*_q), and
// rdata is registered every cycle with no logic in front (rdata_q).

module pc_core
  import genasm_pkg::*;
(
  input  logic clk,         // clk_core
  input  logic rst_n,       // rst_core_n: asynchronous assert, synchronous deassert
  // SPI (from/to the pads)
  input  logic spi_rst_n,   // asynchronous
  input  logic spi_sclk,
  input  logic spi_cs_n,
  input  logic spi_mosi,
  output logic spi_miso,
  // status inputs, asynchronous to clk
  input  logic pll_lock,
  input  logic pll_bypass,
  // to the pad
  output logic heartbeat
);

  localparam logic [SPI_ADDR_W-1:0] A_ID          = 10'h100;
  localparam logic [SPI_ADDR_W-1:0] A_SCRATCH     = 10'h101;
  localparam logic [SPI_ADDR_W-1:0] A_LFSR        = 10'h102;
  localparam logic [SPI_ADDR_W-1:0] A_STATUS      = 10'h103;
  localparam logic [SPI_ADDR_W-1:0] A_CTRL        = 10'h104;
  localparam logic [SPI_ADDR_W-1:0] A_CHECKSUM_LO = 10'h105;
  localparam logic [SPI_ADDR_W-1:0] A_CHECKSUM_HI = 10'h106;

  localparam logic [31:0] ID_VALUE   = 32'h4745_4E30;  // "GEN0"
  localparam logic [63:0] LFSR_RESET = 64'h1;

  function automatic logic [63:0] lfsr_step(logic [63:0] s);
    return {s[62:0], s[63] ^ s[62] ^ s[60] ^ s[59]};
  endfunction

  // ---------------------------------------------------------------- SPI
  logic                  req_valid;
  logic [SPI_OP_W-1:0]   req_op;
  logic [SPI_ADDR_W-1:0] req_addr;
  logic [SPI_DATA_W-1:0] req_wdata;
  logic                  rsp_valid;
  logic [SPI_DATA_W-1:0] rsp_data;

  spi_slave u_spi (
    .spi_rst_n(spi_rst_n),
    .sclk     (spi_sclk),
    .cs_n     (spi_cs_n),
    .mosi     (spi_mosi),
    .miso     (spi_miso),
    .clk      (clk),
    .rst_n    (rst_n),
    .req_valid(req_valid),
    .req_op   (req_op),
    .req_addr (req_addr),
    .req_wdata(req_wdata),
    .rsp_valid(rsp_valid),
    .rsp_data (rsp_data)
  );

  // ---------------------------------------------------------------- status synchronizers
  logic lock_s, bypass_s;

  sync2 #(.WIDTH(2)) u_status_sync (
    .clk  (clk),
    .rst_n(rst_n),
    .d    ({pll_bypass, pll_lock}),
    .q    ({bypass_s, lock_s})
  );

  // ---------------------------------------------------------------- SRAM
  logic        sram_ce_q, sram_we_q;
  logic [6:0]  sram_addr_q;
  logic [63:0] sram_wdata_q, sram_wmask_q;
  logic [63:0] sram_rdata, rdata_q;

  sram_sp_128x64 u_sram (
    .clk  (clk),
    .ce   (sram_ce_q),
    .we   (sram_we_q),
    .addr (sram_addr_q),
    .wdata(sram_wdata_q),
    .wmask(sram_wmask_q),
    .rdata(sram_rdata)
  );

  always_ff @(posedge clk) rdata_q <= sram_rdata;

  // ---------------------------------------------------------------- registers
  logic [31:0] scratch_q;
  logic        lfsr_en_q;
  logic [3:0]  hb_sel_q;
  logic [63:0] lfsr_q;
  logic [63:0] checksum_q;
  logic        done_q;

  // Fill / checksum engine
  typedef enum logic [1:0] {ENG_IDLE, ENG_FILL, ENG_CHECK, ENG_DRAIN} eng_t;
  eng_t        eng_q;
  logic [6:0]  eng_row_q;
  logic        check_pending_q;  // checksum queued behind a fill
  logic [2:0]  ck_pipe_q;        // checksum read in flight: [0] SRAM sampling, [1] Q valid, [2] rdata_q valid
  logic        busy;

  // SPI command execution: SRAM reads take three cycles.
  logic [2:0]  rd_pipe_q;        // same stages as ck_pipe_q, for an SPI read
  logic        rd_half_q;        // half selected by the SPI read in flight

  assign busy = (eng_q != ENG_IDLE);

  // Decode of the current request
  logic is_sram, is_read, is_write;
  assign is_sram  = (req_addr[9:8] == 2'b00);
  assign is_read  = (req_op == SPI_OP_READ);
  assign is_write = (req_op == SPI_OP_WRITE);

  logic start_fill, start_check;
  assign start_fill  = req_valid && is_write && (req_addr == A_CTRL) && !busy && req_wdata[1];
  assign start_check = req_valid && is_write && (req_addr == A_CTRL) && !busy && req_wdata[2];

  logic [31:0] reg_rdata;
  always_comb begin
    unique case (req_addr)
      A_ID:          reg_rdata = ID_VALUE;
      A_SCRATCH:     reg_rdata = scratch_q;
      A_LFSR:        reg_rdata = lfsr_q[31:0];
      A_STATUS:      reg_rdata = {28'h0, done_q, busy, bypass_s, lock_s};
      A_CTRL:        reg_rdata = {24'h0, hb_sel_q, 1'b0,
                                  (eng_q == ENG_CHECK) || (eng_q == ENG_DRAIN) || check_pending_q,
                                  (eng_q == ENG_FILL), lfsr_en_q};
      A_CHECKSUM_LO: reg_rdata = checksum_q[31:0];
      A_CHECKSUM_HI: reg_rdata = checksum_q[63:32];
      default:       reg_rdata = 32'h0;
    endcase
  end

  // Control registers (reset to 0: asynchronous reset)
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      scratch_q <= '0;
      lfsr_en_q <= 1'b0;
      hb_sel_q  <= '0;
    end else if (req_valid && is_write) begin
      if (req_addr == A_SCRATCH) scratch_q <= req_wdata;
      if (req_addr == A_CTRL) begin
        lfsr_en_q <= req_wdata[0];
        hb_sel_q  <= req_wdata[7:4];
      end
    end
  end

  // LFSR (resets to a nonzero value: synchronous reset)
  always_ff @(posedge clk) begin
    if (!rst_n)                          lfsr_q <= LFSR_RESET;
    else if (start_fill)                 lfsr_q <= {scratch_q, 32'hFFFF_FFFF};
    else if (lfsr_en_q || eng_q == ENG_FILL) lfsr_q <= lfsr_step(lfsr_q);
  end

  // Engine, SPI response and SRAM port
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      eng_q           <= ENG_IDLE;
      eng_row_q       <= '0;
      check_pending_q <= 1'b0;
      ck_pipe_q       <= '0;
      checksum_q      <= '0;
      done_q          <= 1'b0;
      rd_pipe_q       <= '0;
      rd_half_q       <= 1'b0;
      rsp_valid       <= 1'b0;
      rsp_data        <= '0;
      sram_ce_q       <= 1'b0;
      sram_we_q       <= 1'b0;
      sram_addr_q     <= '0;
      sram_wdata_q    <= '0;
      sram_wmask_q    <= '0;
    end else begin
      // defaults: no SRAM access, no response
      sram_ce_q <= 1'b0;
      sram_we_q <= 1'b0;
      rsp_valid <= 1'b0;

      // ------------------------------------------------ checksum pipeline
      ck_pipe_q <= {ck_pipe_q[1:0], 1'b0};
      if (ck_pipe_q[2]) checksum_q <= checksum_q ^ rdata_q;

      // ------------------------------------------------ engine
      unique case (eng_q)
        ENG_IDLE: begin
          if (start_fill) begin
            eng_q           <= ENG_FILL;
            eng_row_q       <= '0;
            check_pending_q <= start_check;
            done_q          <= 1'b0;
          end else if (start_check) begin
            eng_q      <= ENG_CHECK;
            eng_row_q  <= '0;
            checksum_q <= '0;
            done_q     <= 1'b0;
          end
        end
        ENG_FILL: begin
          sram_ce_q    <= 1'b1;
          sram_we_q    <= 1'b1;
          sram_addr_q  <= eng_row_q;
          sram_wdata_q <= lfsr_q;
          sram_wmask_q <= '1;
          eng_row_q    <= eng_row_q + 1'b1;
          if (eng_row_q == 7'd127) begin
            if (check_pending_q) begin
              eng_q           <= ENG_CHECK;
              check_pending_q <= 1'b0;
              checksum_q      <= '0;
            end else begin
              eng_q  <= ENG_IDLE;
              done_q <= 1'b1;
            end
          end
        end
        ENG_CHECK: begin
          sram_ce_q    <= 1'b1;
          sram_we_q    <= 1'b0;
          sram_addr_q  <= eng_row_q;
          ck_pipe_q[0] <= 1'b1;
          eng_row_q    <= eng_row_q + 1'b1;
          if (eng_row_q == 7'd127) eng_q <= ENG_DRAIN;
        end
        ENG_DRAIN: begin
          // the last read's data reaches CHECKSUM when ck_pipe_q[2] is set
          if (ck_pipe_q == 3'b100) begin
            eng_q  <= ENG_IDLE;
            done_q <= 1'b1;
          end
        end
      endcase

      // ------------------------------------------------ SPI commands
      rd_pipe_q <= {rd_pipe_q[1:0], 1'b0};
      if (rd_pipe_q[2]) begin
        rsp_valid <= 1'b1;
        rsp_data  <= rd_half_q ? rdata_q[63:32] : rdata_q[31:0];
      end

      if (req_valid) begin
        if (is_sram && !busy && (is_read || is_write)) begin
          sram_ce_q   <= 1'b1;
          sram_we_q   <= is_write;
          sram_addr_q <= req_addr[7:1];
          if (is_write) begin
            sram_wdata_q <= {req_wdata, req_wdata};
            sram_wmask_q <= req_addr[0] ? {32'hFFFF_FFFF, 32'h0} : {32'h0, 32'hFFFF_FFFF};
            rsp_valid    <= 1'b1;
            rsp_data     <= req_wdata;
          end else begin
            rd_pipe_q[0] <= 1'b1;
            rd_half_q    <= req_addr[0];
          end
        end else begin
          rsp_valid <= 1'b1;
          if (is_write)                rsp_data <= req_wdata;
          else if (is_read && !is_sram) rsp_data <= reg_rdata;
          else                          rsp_data <= '0;  // no-op, or SRAM read while busy
        end
      end
    end
  end

  // ---------------------------------------------------------------- heartbeat
  logic [19:0] hb_cnt_q;
  logic        heartbeat_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      hb_cnt_q    <= '0;
      heartbeat_q <= 1'b0;
    end else begin
      hb_cnt_q    <= hb_cnt_q + 1'b1;
      heartbeat_q <= hb_cnt_q[5'd4 + 5'(hb_sel_q)];
    end
  end

  assign heartbeat = heartbeat_q;

endmodule
