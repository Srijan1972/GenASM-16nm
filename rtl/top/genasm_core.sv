// rtl/top/genasm_core.sv -- M1 core: everything inside the pads except clock and reset generation.
//
//   spi_slave (unchanged from M0) + register file      spec section 3.2
//   stream_rx -> dc_ctrl -> dc_array -> dc_ctrl -> stream_tx    spec sections 4 and 8
//   dc_sram (8 x TS6)                                  spec section 8.2
//
// Clock domains: clk (clk_core) for everything except the SPI shift logic inside spi_slave
// (spi_sclk) and the stream side of the two async FIFOs (clk_stream). All crossings are inside
// spi_slave, sync2 and async_fifo (spec section 6.3).
//
// Register map (spec section 3.2). Other addresses read 0 and ignore writes. Counters are 32 bits
// and wrap; CTRL bit 1 clears them.
//   0x000-0x0FF DC_SRAM RO  one DC-SRAM bank (CTRL[10:8]) as 256 x 32-bit halves: addr[7:1] = row,
//                          addr[0] = half (0 = bits 31:0). Reads 0 while dc_busy; read it while
//                          STATUS.idle = 1. Writes are ignored. For bring-up and tests: the text
//                          beyond base m-1+dmax never changes a result, so only this read shows
//                          that every bank holds what the loader wrote.
//   0x100 ID           RO  32'h4745_4E31 ("GEN1")
//   0x101 SCRATCH      RW  0
//   0x102 CONFIG       RO  {NUM_PE[7:0], PAT_MAX[7:0], TEXT_MAX[15:0]}
//   0x103 STATUS       RO  0 pll_lock (sync), 1 bypass (sync), 2 rx_busy, 3 dc_busy, 4 tx_busy,
//                          5 slot 0 full, 6 slot 1 full, 7 idle (bits 2..6 all 0)
//   0x104 CTRL         RW  0 hold (do not start new tasks); 1 clear (write 1: clear the counters,
//                          reads 0); 7:4 heartbeat select; 10:8 DC-SRAM bank for 0x000-0x0FF
//   0x105 TASKS_IN     RO  headers received (MAGIC found), rejected ones included
//   0x106 TASKS_OUT    RO  result records handed to the output stream
//   0x107 SYNC_DROPS   RO  bytes dropped while looking for MAGIC
//   0x108 REJECTS      RO  headers rejected
//   0x109 LAST_RESULT  RO  {8'h0, TAG, 6'b0 STATUS, ED} of the last result
//   0x10A LAST_CYCLES  RO  core cycles of the last DC run, start to result
//   0x10B DC_CYCLES    RO  core cycles with a task in the runner, since the last clear
//
// heartbeat = bit (4 + CTRL[7:4]) of a free-running counter, as in M0 (spec section 3.1).

module genasm_core
  import genasm_pkg::*;
(
  input  logic                clk,           // clk_core
  input  logic                rst_n,         // rst_core_n: asynchronous assert, synchronous deassert
  // SPI (from/to the pads)
  input  logic                spi_rst_n,     // asynchronous
  input  logic                spi_sclk,
  input  logic                spi_cs_n,
  input  logic                spi_mosi,
  output logic                spi_miso,
  // status inputs, asynchronous to clk
  input  logic                pll_lock,
  input  logic                pll_bypass,
  output logic                heartbeat,
  // streams (clk_stream domain)
  input  logic                clk_stream,
  input  logic                rst_stream_n,  // asynchronous assert, synchronous deassert on clk_stream
  input  logic [STREAM_W-1:0] si_data,
  input  logic                si_valid,
  output logic                si_ready,
  output logic [STREAM_W-1:0] so_data,
  output logic                so_valid,
  input  logic                so_ready
);

  localparam int D_W   = $clog2(NUM_PE);
  localparam int MSB_W = $clog2(WORD);

  localparam logic [SPI_ADDR_W-1:0] A_ID          = 10'h100;
  localparam logic [SPI_ADDR_W-1:0] A_SCRATCH     = 10'h101;
  localparam logic [SPI_ADDR_W-1:0] A_CONFIG      = 10'h102;
  localparam logic [SPI_ADDR_W-1:0] A_STATUS      = 10'h103;
  localparam logic [SPI_ADDR_W-1:0] A_CTRL        = 10'h104;
  localparam logic [SPI_ADDR_W-1:0] A_TASKS_IN    = 10'h105;
  localparam logic [SPI_ADDR_W-1:0] A_TASKS_OUT   = 10'h106;
  localparam logic [SPI_ADDR_W-1:0] A_SYNC_DROPS  = 10'h107;
  localparam logic [SPI_ADDR_W-1:0] A_REJECTS     = 10'h108;
  localparam logic [SPI_ADDR_W-1:0] A_LAST_RESULT = 10'h109;
  localparam logic [SPI_ADDR_W-1:0] A_LAST_CYCLES = 10'h10A;
  localparam logic [SPI_ADDR_W-1:0] A_DC_CYCLES   = 10'h10B;

  localparam logic [31:0] ID_VALUE     = 32'h4745_4E31;  // "GEN1"
  localparam logic [31:0] CONFIG_VALUE = {8'(NUM_PE), 8'(PAT_MAX), 16'(TEXT_MAX)};

  // ================================================================ SPI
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

  logic lock_s, bypass_s;

  sync2 #(.WIDTH(2)) u_status_sync (
    .clk  (clk),
    .rst_n(rst_n),
    .d    ({pll_bypass, pll_lock}),
    .q    ({bypass_s, lock_s})
  );

  // ================================================================ datapath
  // stream_rx -> dc_ctrl
  logic        tok_valid, tok_ready, tok_last;
  tok_kind_t   tok_kind;
  logic [1:0]  tok_base;
  logic [7:0]  hdr_tag, hdr_k;
  logic        hdr_mode, hdr_bad;
  logic [6:0]  hdr_m;
  logic [14:0] hdr_n;
  logic        ev_drop, ev_task, ev_reject, rx_busy;
  logic        hold_q;

  stream_rx u_stream_rx (
    .clk_s    (clk_stream),
    .rst_s_n  (rst_stream_n),
    .si_data  (si_data),
    .si_valid (si_valid),
    .si_ready (si_ready),
    .clk      (clk),
    .rst_n    (rst_n),
    .hold     (hold_q),
    .tok_valid(tok_valid),
    .tok_ready(tok_ready),
    .tok_kind (tok_kind),
    .tok_base (tok_base),
    .tok_last (tok_last),
    .hdr_tag  (hdr_tag),
    .hdr_mode (hdr_mode),
    .hdr_k    (hdr_k),
    .hdr_m    (hdr_m),
    .hdr_n    (hdr_n),
    .hdr_bad  (hdr_bad),
    .ev_drop  (ev_drop),
    .ev_task  (ev_task),
    .ev_reject(ev_reject),
    .busy     (rx_busy)
  );

  // dc_ctrl <-> dc_sram. The read port is shared with the SPI debug read, which is only issued
  // while dc_ctrl's runner is idle (it reads only while running); the read tag routes the data.
  logic             sram_we, sram_re, sram_rvalid;
  logic [DC_AW-1:0] sram_waddr, sram_raddr;
  bv_t              sram_wdata, sram_rdata;
  logic             dbg_re;
  logic [DC_AW-1:0] dbg_raddr;
  logic             m_rvalid, m_rtag;

  dc_sram u_dc_sram (
    .clk    (clk),
    .rst_n  (rst_n),
    .we     (sram_we),
    .waddr  (sram_waddr),
    .wdata  (sram_wdata),
    .re     (sram_re | dbg_re),
    .raddr  (dbg_re ? dbg_raddr : sram_raddr),
    .rtag_in(dbg_re),
    .rvalid (m_rvalid),
    .rtag   (m_rtag),
    .rdata  (sram_rdata)
  );

  assign sram_rvalid = m_rvalid & ~m_rtag;

  // dc_ctrl <-> dc_array
  logic             a_valid, a_first, a_last, a_mode;
  logic [D_W-1:0]   a_dmax;
  logic [MSB_W-1:0] a_msb;
  bv_t              a_pm;
  logic             a_res_valid, a_res_found;
  logic [D_W-1:0]   a_res_ed;

  // dc_ctrl -> stream_tx
  logic             res_valid, res_ready;
  logic [7:0]       res_tag, res_ed;
  res_status_t      res_status;
  logic [1:0]       slot_full;
  logic             dc_busy, ev_done, tx_busy;
  logic [31:0]      last_cycles;

  dc_ctrl #(
    .NUM_PE(NUM_PE)
  ) u_dc_ctrl (
    .clk        (clk),
    .rst_n      (rst_n),
    .tok_valid  (tok_valid),
    .tok_ready  (tok_ready),
    .tok_kind   (tok_kind),
    .tok_base   (tok_base),
    .tok_last   (tok_last),
    .hdr_tag    (hdr_tag),
    .hdr_mode   (hdr_mode),
    .hdr_k      (hdr_k),
    .hdr_m      (hdr_m),
    .hdr_n      (hdr_n),
    .hdr_bad    (hdr_bad),
    .sram_we    (sram_we),
    .sram_waddr (sram_waddr),
    .sram_wdata (sram_wdata),
    .sram_re    (sram_re),
    .sram_raddr (sram_raddr),
    .sram_rvalid(sram_rvalid),
    .sram_rdata (sram_rdata),
    .a_valid    (a_valid),
    .a_first    (a_first),
    .a_last     (a_last),
    .a_mode     (a_mode),
    .a_dmax     (a_dmax),
    .a_msb      (a_msb),
    .a_pm       (a_pm),
    .a_res_valid(a_res_valid),
    .a_res_found(a_res_found),
    .a_res_ed   (a_res_ed),
    .res_valid  (res_valid),
    .res_ready  (res_ready),
    .res_tag    (res_tag),
    .res_status (res_status),
    .res_ed     (res_ed),
    .slot_full  (slot_full),
    .dc_busy    (dc_busy),
    .ev_done    (ev_done),
    .last_cycles(last_cycles)
  );

  // The chip runs one pass (NUM_PE >= PAT_MAX levels); the pass inputs are tied off.
  dc_array #(
    .NUM_PE(NUM_PE),
    .PASSES(1)
  ) u_dc_array (
    .clk      (clk),
    .rst_n    (rst_n),
    .in_valid (a_valid),
    .in_first (a_first),
    .in_last  (a_last),
    .in_mode  (a_mode),
    .in_pass  (1'b0),
    .in_dmax  (a_dmax),
    .in_msb   (a_msb),
    .in_pm    (a_pm),
    .in_r     ('1),
    .in_old   ('1),
    .in_found (1'b0),
    .in_ed    ('0),
    .out_valid(),
    .out_first(),
    .out_last (),
    .out_pass (),
    .out_r    (),
    .out_old  (),
    .out_found(),
    .out_ed   (),
    .res_valid(a_res_valid),
    .res_found(a_res_found),
    .res_ed   (a_res_ed)
  );

  stream_tx u_stream_tx (
    .clk       (clk),
    .rst_n     (rst_n),
    .res_valid (res_valid),
    .res_ready (res_ready),
    .res_tag   (res_tag),
    .res_status(res_status),
    .res_ed    (res_ed),
    .busy      (tx_busy),
    .clk_s     (clk_stream),
    .rst_s_n   (rst_stream_n),
    .so_data   (so_data),
    .so_valid  (so_valid),
    .so_ready  (so_ready)
  );

  // ================================================================ registers
  logic [31:0] scratch_q;
  logic [3:0]  hb_sel_q;
  logic [2:0]  dbg_bank_q;
  logic        dbg_pend_q, dbg_half_q;
  logic        ev_task_q, ev_done_q, ev_drop_q, ev_reject_q, dc_busy_q;
  logic [31:0] tasks_in_q, tasks_out_q, sync_drops_q, rejects_q, dc_cycles_q;
  logic [31:0] last_result_q;

  logic is_read, is_write, is_sram, wr_ctrl, clear;
  assign is_read  = (req_op == SPI_OP_READ);
  assign is_write = (req_op == SPI_OP_WRITE);
  assign is_sram  = (req_addr[9:8] == 2'b00);
  assign wr_ctrl  = req_valid && is_write && (req_addr == A_CTRL);
  assign clear    = wr_ctrl && req_wdata[1];

  // SPI read of the DC-SRAM: one read on the shared port, answered when its data returns.
  assign dbg_re    = req_valid && is_read && is_sram && !dc_busy;
  assign dbg_raddr = {dbg_bank_q, req_addr[7:1]};

  logic [7:0] status;
  logic       idle;
  assign idle   = !rx_busy && !dc_busy && !tx_busy && (slot_full == '0);
  assign status = {idle, slot_full, tx_busy, dc_busy, rx_busy, bypass_s, lock_s};

  logic [31:0] reg_rdata;
  always_comb begin
    unique case (req_addr)
      A_ID:          reg_rdata = ID_VALUE;
      A_SCRATCH:     reg_rdata = scratch_q;
      A_CONFIG:      reg_rdata = CONFIG_VALUE;
      A_STATUS:      reg_rdata = {24'h0, status};
      A_CTRL:        reg_rdata = {21'h0, dbg_bank_q, hb_sel_q, 3'b0, hold_q};
      A_TASKS_IN:    reg_rdata = tasks_in_q;
      A_TASKS_OUT:   reg_rdata = tasks_out_q;
      A_SYNC_DROPS:  reg_rdata = sync_drops_q;
      A_REJECTS:     reg_rdata = rejects_q;
      A_LAST_RESULT: reg_rdata = last_result_q;
      A_LAST_CYCLES: reg_rdata = last_cycles;
      A_DC_CYCLES:   reg_rdata = dc_cycles_q;
      default:       reg_rdata = 32'h0;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      scratch_q     <= '0;
      hold_q        <= 1'b0;
      hb_sel_q      <= '0;
      dbg_bank_q    <= '0;
      dbg_pend_q    <= 1'b0;
      dbg_half_q    <= 1'b0;
      ev_task_q     <= 1'b0;
      ev_done_q     <= 1'b0;
      ev_drop_q     <= 1'b0;
      ev_reject_q   <= 1'b0;
      dc_busy_q     <= 1'b0;
      tasks_in_q    <= '0;
      tasks_out_q   <= '0;
      sync_drops_q  <= '0;
      rejects_q     <= '0;
      dc_cycles_q   <= '0;
      last_result_q <= '0;
      rsp_valid     <= 1'b0;
      rsp_data      <= '0;
    end else begin
      // SPI: every command is answered in the next cycle, except a DC-SRAM read, which is
      // answered when its data returns (4 cycles; spec 3.0 t_GAP allows 16)
      rsp_valid <= 1'b0;
      if (dbg_re) begin
        dbg_pend_q <= 1'b1;
        dbg_half_q <= req_addr[0];
      end else if (req_valid) begin
        rsp_valid <= 1'b1;
        if (is_write)               rsp_data <= req_wdata;
        else if (is_read && is_sram) rsp_data <= '0;          // runner busy
        else if (is_read)           rsp_data <= reg_rdata;
        else                        rsp_data <= '0;
      end
      if (dbg_pend_q && m_rvalid && m_rtag) begin
        dbg_pend_q <= 1'b0;
        rsp_valid  <= 1'b1;
        rsp_data   <= dbg_half_q ? sram_rdata[63:32] : sram_rdata[31:0];
      end
      if (req_valid && is_write && req_addr == A_SCRATCH) scratch_q <= req_wdata;
      if (wr_ctrl) begin
        hold_q     <= req_wdata[0];
        hb_sel_q   <= req_wdata[7:4];
        dbg_bank_q <= req_wdata[10:8];
      end

      // counters (events registered first, so the counters are off the stream paths)
      if (clear) begin
        tasks_in_q   <= '0;
        tasks_out_q  <= '0;
        sync_drops_q <= '0;
        rejects_q    <= '0;
        dc_cycles_q  <= '0;
      end else begin
        if (ev_task_q)   tasks_in_q   <= tasks_in_q + 1'b1;
        if (ev_done_q)   tasks_out_q  <= tasks_out_q + 1'b1;
        if (ev_drop_q)   sync_drops_q <= sync_drops_q + 1'b1;
        if (ev_reject_q) rejects_q    <= rejects_q + 1'b1;
        if (dc_busy_q)   dc_cycles_q  <= dc_cycles_q + 1'b1;
      end
      ev_task_q   <= ev_task;
      ev_done_q   <= ev_done;
      ev_drop_q   <= ev_drop;
      ev_reject_q <= ev_reject;
      dc_busy_q   <= dc_busy;
      if (ev_done) last_result_q <= {8'h0, res_tag, 6'b0, res_status, res_ed};
    end
  end

  // ================================================================ heartbeat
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
