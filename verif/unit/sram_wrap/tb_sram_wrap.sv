// verif/unit/sram_wrap/tb_sram_wrap.sv -- unit test of rtl/mem/sram_sp_128x64.sv and
// rtl/mem/sram_2p_128x64.sv (M0 task L-6, "Done when" of S-3).
//
// Runs twice from the unit regression: as `sram_wrap` with the TSMC macro models and as
// `sram_wrap_behav` with +define+GENASM_SRAM_BEHAV. Both runs are compared against the same
// scoreboard, which implements the behavior written in the wrappers' header comments:
//   * a read returns mem[addr] exactly one cycle later, and rdata holds until the next read;
//   * a write changes only the bits whose wmask bit is 1 and leaves rdata alone;
//   * ce = 0 (single-port) / re = we = 0 (two-port) changes nothing;
//   * unknown control inputs: see the wrappers (section 4 of this test).
//
// One case is checked differently in the two runs: a two-port read of the row that is being
// written at the same edge. The behavioral model returns X in the bits being written. The TSMC
// model (with TSMC_CM_UNIT_DELAY) prints a contention error and schedules both the old data
// and X on Q at the same time, so the result is X or the old data depending on the simulator's
// event order. The test therefore requires X from the behavioral model and accepts anything in
// those bits from the TSMC model; the design must never rely on this case.
//
// rdata is checked twice per cycle: at the falling clock edge (the output has settled within
// half a cycle, as the 1 GHz timing needs) and at the next rising edge (what a consumer flop
// captures).

`include "genasm_tb_macros.svh"

module tb;
  timeunit 1ns;
  timeprecision 1ps;

  import genasm_tb_pkg::*;

  `TB_WAVES

  localparam int ROWS = 128;

  logic clk = 1'b0;
  always #0.5 clk = ~clk;

  // ---------------------------------------------------------------- single-port wrapper
  logic        sp_ce = 1'b0, sp_we = 1'b0;
  logic [6:0]  sp_addr = '0;
  logic [63:0] sp_wdata = '0, sp_wmask = '0;
  wire  [63:0] sp_rdata;

  sram_sp_128x64 u_sp (
    .clk  (clk),
    .ce   (sp_ce),
    .we   (sp_we),
    .addr (sp_addr),
    .wdata(sp_wdata),
    .wmask(sp_wmask),
    .rdata(sp_rdata)
  );

  // ---------------------------------------------------------------- two-port wrapper
  logic        tp_we = 1'b0, tp_re = 1'b0;
  logic [6:0]  tp_waddr = '0, tp_raddr = '0;
  logic [63:0] tp_wdata = '0, tp_wmask = '0;
  wire  [63:0] tp_rdata;

  sram_2p_128x64 u_tp (
    .clk  (clk),
    .we   (tp_we),
    .waddr(tp_waddr),
    .wdata(tp_wdata),
    .wmask(tp_wmask),
    .re   (tp_re),
    .raddr(tp_raddr),
    .rdata(tp_rdata)
  );

  // ---------------------------------------------------------------- scoreboards
  // The inputs are driven with nonblocking assignments at the rising edge, so these blocks
  // see the values the memory samples at the same edge.

  logic [63:0] sp_mem [ROWS];
  logic [63:0] sp_q;             // expected rdata
  bit          sp_q_valid = 0;   // 0 until the first read (rdata is undefined before it)
  int unsigned sp_reads = 0, sp_writes = 0, sp_idles = 0;

  function automatic void write_bits(ref logic [63:0] row, input logic [63:0] data,
                                     input logic [63:0] mask);
    for (int b = 0; b < 64; b++) begin
      if (mask[b] === 1'b1)      row[b] = data[b];
      else if (mask[b] !== 1'b0) row[b] = 1'bx;
    end
  endfunction

  always @(posedge clk) begin
    if (sp_q_valid) `CHECK_EQ(sp_rdata, sp_q);
    if (sp_ce === 1'b1) begin
      if (sp_we === 1'b0) begin
        sp_q       = $isunknown(sp_addr) ? 'x : sp_mem[sp_addr];
        sp_q_valid = 1;
        sp_reads++;
      end else if (sp_we === 1'b1) begin
        if ($isunknown(sp_addr)) foreach (sp_mem[r]) sp_mem[r] = 'x;
        else                     write_bits(sp_mem[sp_addr], sp_wdata, sp_wmask);
        sp_writes++;
      end else begin
        sp_q = 'x;
        foreach (sp_mem[r]) sp_mem[r] = 'x;
      end
    end else if (sp_ce === 1'b0) begin
      sp_idles++;
    end else begin
      sp_q = 'x;
      foreach (sp_mem[r]) sp_mem[r] = 'x;
    end
  end

  always @(negedge clk) begin
    if (sp_q_valid) `CHECK_EQ(sp_rdata, sp_q);
  end

  logic [63:0] tp_mem [ROWS];
  logic [63:0] tp_q;
  logic [63:0] tp_q_any = '0;    // bits of rdata the TSMC model leaves undefined (see the header)
  bit          tp_q_valid = 0;
  int unsigned tp_reads = 0, tp_writes = 0, tp_both = 0, tp_contention = 0;

  // With the TSMC model, bits in tp_q_any are forced to 1 on both sides before comparing.
  task automatic tp_check();
    if (!tp_q_valid) return;
`ifdef GENASM_SRAM_BEHAV
    `CHECK_EQ(tp_rdata, tp_q);
`else
    `CHECK_EQ(tp_rdata | tp_q_any, tp_q | tp_q_any);
`endif
  endtask

  always @(posedge clk) begin
    tp_check();
    // Read port first: it sees the array before this edge's write.
    if (tp_re === 1'b1) begin
      tp_q     = $isunknown(tp_raddr) ? 'x : tp_mem[tp_raddr];
      tp_q_any = '0;
      if (tp_we === 1'b1 && tp_raddr === tp_waddr) begin
        for (int b = 0; b < 64; b++) begin
          if (tp_wmask[b] !== 1'b0) begin
            tp_q[b]     = 1'bx;
            tp_q_any[b] = 1'b1;
          end
        end
        tp_contention++;
      end
      tp_q_valid = 1;
      tp_reads++;
      if (tp_we === 1'b1) tp_both++;
    end else if (tp_re !== 1'b0) begin
      tp_q     = 'x;
      tp_q_any = '0;
    end
    if (tp_we === 1'b1) begin
      if ($isunknown(tp_waddr)) foreach (tp_mem[r]) tp_mem[r] = 'x;
      else                      write_bits(tp_mem[tp_waddr], tp_wdata, tp_wmask);
      tp_writes++;
    end else if (tp_we !== 1'b0) begin
      foreach (tp_mem[r]) tp_mem[r] = 'x;
    end
  end

  always @(negedge clk) tp_check();

  // ---------------------------------------------------------------- stimulus helpers

  function automatic logic [63:0] rand64();
    return {$urandom(), $urandom()};
  endfunction

  // Masks that matter to the design (all, none, one 32-bit half as pc_core uses) and random ones.
  function automatic logic [63:0] rand_mask();
    case ($urandom_range(7))
      0, 1:    return '1;
      2:       return '0;
      3:       return 64'h0000_0000_FFFF_FFFF;
      4:       return 64'hFFFF_FFFF_0000_0000;
      5:       return 64'h1 << $urandom_range(63);
      default: return rand64();
    endcase
  endfunction

  // Most accesses go to a few rows so that reads hit recently written data.
  function automatic logic [6:0] rand_addr();
    if ($urandom_range(3) == 0) return 7'($urandom_range(ROWS - 1));
    return 7'($urandom_range(7) * 17);
  endfunction

  task automatic sp_op(input logic ce, input logic we, input logic [6:0] addr,
                       input logic [63:0] wdata, input logic [63:0] wmask);
    @(posedge clk);
    sp_ce    <= ce;
    sp_we    <= we;
    sp_addr  <= addr;
    sp_wdata <= wdata;
    sp_wmask <= wmask;
  endtask

  task automatic tp_op(input logic we, input logic [6:0] waddr, input logic [63:0] wdata,
                       input logic [63:0] wmask, input logic re, input logic [6:0] raddr);
    @(posedge clk);
    tp_we    <= we;
    tp_waddr <= waddr;
    tp_wdata <= wdata;
    tp_wmask <= wmask;
    tp_re    <= re;
    tp_raddr <= raddr;
  endtask

  task automatic both_idle(int cycles);
    repeat (cycles) begin
      @(posedge clk);
      sp_ce <= 1'b0;
      sp_we <= 1'b0;
      tp_we <= 1'b0;
      tp_re <= 1'b0;
    end
  endtask

  // Reads every row of both memories and compares it with the scoreboard.
  task automatic read_all();
    for (int r = 0; r < ROWS; r++) begin
      fork
        sp_op(1'b1, 1'b0, 7'(r), '0, '0);
        tp_op(1'b0, '0, '0, '0, 1'b1, 7'(r));
      join
    end
    both_idle(2);
  endtask

  // ---------------------------------------------------------------- test
  initial tb_watchdog(1ms);

  initial begin
    logic [6:0] a, b;

    both_idle(4);

    // 1. Write every row once (the array starts undefined), then read everything back.
    for (int r = 0; r < ROWS; r++) begin
      fork
        sp_op(1'b1, 1'b1, 7'(r), rand64(), '1);
        tp_op(1'b1, 7'(r), rand64(), '1, 1'b0, '0);
      join
    end
    read_all();

    // 2. Random reads, writes, masks and idle cycles. The two-port memory never reads the
    //    address it is writing here; that case is section 3.
    repeat (30000) begin
      a = rand_addr();
      b = rand_addr();
      if (b == a) b = a ^ 7'h01;
      fork
        sp_op($urandom_range(9) != 0, $urandom_range(1), rand_addr(), rand64(), rand_mask());
        tp_op($urandom_range(2) != 0, a, rand64(), rand_mask(), $urandom_range(2) != 0, b);
      join
    end
    read_all();

    // Back-to-back reads of different rows, and rdata held through writes and idle cycles.
    for (int r = 0; r < 16; r++) sp_op(1'b1, 1'b0, 7'(r * 8), '0, '0);
    sp_op(1'b1, 1'b1, 7'd3, rand64(), '1);
    sp_op(1'b0, 1'b1, 7'd4, rand64(), '1); // ce = 0: must not write
    sp_op(1'b0, 1'b0, 7'd5, '0, '0);
    sp_op(1'b1, 1'b0, 7'd4, '0, '0);
    both_idle(3);

    // 3. Two-port: read and write of the same row at the same edge. The bits being written
    //    are undefined in the read (see the header) and the write completes (checked by the
    //    read that follows and by read_all).
    repeat (200) begin
      a = rand_addr();
      tp_op(1'b1, a, rand64(), rand_mask(), 1'b1, a);
      tp_op(1'b0, '0, '0, '0, 1'b1, a);
    end
    read_all();
    `CHECK_TRUE(tp_contention >= 200);

    // 4. Unknown inputs, as documented in the wrappers.
    //    An X mask bit writes X to that bit only.
    sp_op(1'b1, 1'b1, 7'd10, 64'h0123_4567_89AB_CDEF, {32'hFFFF_FFFF, 28'h0, 4'bxxxx});
    sp_op(1'b1, 1'b0, 7'd10, '0, '0);
    tp_op(1'b1, 7'd10, 64'h0123_4567_89AB_CDEF, {32'hFFFF_FFFF, 28'h0, 4'bxxxx}, 1'b0, '0);
    tp_op(1'b0, '0, '0, '0, 1'b1, 7'd10);
    both_idle(2);
    //    An X address in a read makes rdata X and leaves the array alone.
    sp_op(1'b1, 1'b0, 7'bxxx_xxxx, '0, '0);
    tp_op(1'b0, '0, '0, '0, 1'b1, 7'bxxx_xxxx);
    both_idle(2);
    read_all();
    //    An X address in a write corrupts the whole array.
    sp_op(1'b1, 1'b1, 7'b000_00xx, rand64(), '1);
    tp_op(1'b1, 7'b000_00xx, rand64(), '1, 1'b0, '0);
    both_idle(1);
    read_all();
    //    The array is usable again once it has been rewritten.
    for (int r = 0; r < ROWS; r++) begin
      fork
        sp_op(1'b1, 1'b1, 7'(r), rand64(), '1);
        tp_op(1'b1, 7'(r), rand64(), '1, 1'b0, '0);
      join
    end
    read_all();
    //    X on the write enable corrupts the array (single-port: rdata too).
    sp_op(1'b1, 1'bx, 7'd1, rand64(), '1);
    tp_op(1'bx, 7'd1, rand64(), '1, 1'b0, '0);
    both_idle(1);
    read_all();
    for (int r = 0; r < ROWS; r++) begin
      fork
        sp_op(1'b1, 1'b1, 7'(r), rand64(), '1);
        tp_op(1'b1, 7'(r), rand64(), '1, 1'b0, '0);
      join
    end
    //    X on the chip enable (single-port) corrupts the array and rdata; X on the read
    //    enable (two-port) makes rdata X.
    sp_op(1'bx, 1'b0, 7'd1, '0, '0);
    tp_op(1'b0, '0, '0, '0, 1'bx, 7'd1);
    both_idle(2);
    read_all();

    $display("single-port: %0d reads, %0d writes, %0d idle cycles", sp_reads, sp_writes, sp_idles);
    $display("two-port:    %0d reads, %0d writes, %0d cycles with both, %0d on the same row",
             tp_reads, tp_writes, tp_both, tp_contention);
    `CHECK_TRUE(sp_reads > 10000 && sp_writes > 10000 && sp_idles > 1000);
    `CHECK_TRUE(tp_reads > 10000 && tp_writes > 10000 && tp_both > 5000);
    tb_finish();
  end

endmodule
