// rtl/mem/sram_sp_128x64.sv -- 128 x 64 single-port SRAM, project-style (active-high) ports.
//
// Wraps TSMC TS1N16ADFPCLLLVTA128X64M4SWSHOD (decision D-001). The wrapper instantiates the real
// macro in RTL simulation and in synthesis (D-006). +define+GENASM_SRAM_BEHAV selects a faster
// behavioral model with the same cycle behavior as the TSMC model; verif/unit/sram_wrap checks
// that the two agree.
//
// Behavior (both models):
//   * ce = 1, we = 0 at a rising clk edge: read. rdata = mem[addr] after that edge (the cycle
//     after the read was requested) and holds until the next read.
//   * ce = 1, we = 1: write the bits of wdata whose wmask bit is 1. rdata holds its old value.
//   * ce = 0: nothing happens; rdata holds.
//   * X/Z on ce, we or (in a write) addr corrupts the whole array to X, as the TSMC model does.
//     X on addr in a read, or on ce/we, makes rdata X. An X bit of wmask writes X to that bit.
//
// Timing: Q is valid about 0.49 ns after clk at SS, half of the 1 GHz cycle. The consumer must
// register rdata with no logic in front, and ce/we/addr/wdata/wmask must come straight from flops.

module sram_sp_128x64 (
  input  logic        clk,
  input  logic        ce,     // 1 = access this cycle
  input  logic        we,     // 1 = write, 0 = read
  input  logic [6:0]  addr,
  input  logic [63:0] wdata,
  input  logic [63:0] wmask,  // 1 = write this bit
  output logic [63:0] rdata   // valid the cycle after a read; register it immediately
);

`ifdef GENASM_SRAM_BEHAV

  logic [63:0] mem [128];

  task automatic corrupt_all();
    for (int r = 0; r < 128; r++) mem[r] = 'x;
  endtask

  always @(clk) begin
    if (clk === 1'bx || clk === 1'bz) begin
      rdata <= 'x;
      corrupt_all();
    end
  end

  always @(posedge clk) begin
    if (ce === 1'b1) begin
      if (we === 1'b0) begin
        rdata <= $isunknown(addr) ? 'x : mem[addr];
      end else if (we === 1'b1) begin
        if ($isunknown(addr)) begin
          corrupt_all();
        end else begin
          for (int b = 0; b < 64; b++) begin
            if (wmask[b] === 1'b1)      mem[addr][b] = wdata[b];
            else if (wmask[b] !== 1'b0) mem[addr][b] = 1'bx;
          end
        end
      end else begin
        rdata <= 'x;
        corrupt_all();
      end
    end else if (ce !== 1'b0) begin
      rdata <= 'x;
      corrupt_all();
    end
  end

`else

  // Tie-offs from D-001 (TSMC Lab sram_replace.pl). PUDELAY is an output and stays open.
  TS1N16ADFPCLLLVTA128X64M4SWSHOD u_mem (
    .CLK    (clk),
    .CEB    (~ce),
    .WEB    (~we),
    .A      (addr),
    .D      (wdata),
    .BWEB   (~wmask),
    .Q      (rdata),
    .RTSEL  (2'b01),
    .WTSEL  (2'b01),
    .SLP    (1'b0),
    .DSLP   (1'b0),
    .SD     (1'b0),
    .PUDELAY()
  );

`endif

endmodule
