// rtl/mem/sram_2p_128x64.sv -- 128 x 64 two-port SRAM (one write port, one read port), one clock.
//
// Wraps TSMC TS6N16ADFPCLLLVTA128X64M4FWSHOD (decision D-001). Both macro clocks (CLKW, CLKR)
// are connected to clk. As for sram_sp_128x64, the real macro is used both in RTL simulation
// and for synthesis (D-006), and +define+GENASM_SRAM_BEHAV selects a behavioral model with the
// same cycle behavior; verif/unit/sram_wrap checks that the two agree.
//
// Behavior (both models):
//   * we = 1 at a rising clk edge: write the bits of wdata whose wmask bit is 1 to mem[waddr].
//   * re = 1 at a rising clk edge: rdata = mem[raddr] after that edge, held until the next read.
//   * Read and write of the same address at the same edge: the read returns X in every bit the
//     write enables (wmask = 1); the TSMC model also prints a contention error. The write itself
//     completes. Do not rely on read-during-write: the DC-SRAM banking must avoid it.
//   * X/Z on we, or on waddr in a write, corrupts the whole array to X. X on re, or on raddr in a
//     read, makes rdata X. An X bit of wmask writes X to that bit.
//
// Timing: Q is valid about 0.42 ns after clk at SS. Register rdata with no logic in front; all
// inputs must come straight from flops.

module sram_2p_128x64 (
  input  logic        clk,
  // write port
  input  logic        we,     // 1 = write this cycle
  input  logic [6:0]  waddr,
  input  logic [63:0] wdata,
  input  logic [63:0] wmask,  // 1 = write this bit
  // read port
  input  logic        re,     // 1 = read this cycle
  input  logic [6:0]  raddr,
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
    logic [63:0] q;
    bit          do_read;

    // Read port first: it sees the array before this edge's write (only relevant for the
    // contention case, whose written bits are X anyway).
    do_read = 1'b0;
    if (re === 1'b1) begin
      do_read = 1'b1;
      q = $isunknown(raddr) ? 'x : mem[raddr];
      if (we === 1'b1 && raddr === waddr) begin
        for (int b = 0; b < 64; b++)
          if (wmask[b] !== 1'b0) q[b] = 1'bx;
      end
    end else if (re !== 1'b0) begin
      do_read = 1'b1;
      q = 'x;
    end

    // Write port.
    if (we === 1'b1) begin
      if ($isunknown(waddr)) begin
        corrupt_all();
      end else begin
        for (int b = 0; b < 64; b++) begin
          if (wmask[b] === 1'b1)      mem[waddr][b] = wdata[b];
          else if (wmask[b] !== 1'b0) mem[waddr][b] = 1'bx;
        end
      end
    end else if (we !== 1'b0) begin
      corrupt_all();
    end

    if (do_read) rdata <= q;
  end

`else

  // Tie-offs from D-001 (TSMC Lab sram_replace.pl). PUDELAY is an output and stays open.
  TS6N16ADFPCLLLVTA128X64M4FWSHOD u_mem (
    .CLKW   (clk),
    .AA     (waddr),
    .D      (wdata),
    .BWEB   (~wmask),
    .WEB    (~we),
    .CLKR   (clk),
    .AB     (raddr),
    .REB    (~re),
    .Q      (rdata),
    .RCT    (2'b01),
    .WCT    (2'b01),
    .KP     (3'b011),
    .SLP    (1'b0),
    .DSLP   (1'b0),
    .SD     (1'b0),
    .PUDELAY()
  );

`endif

endmodule
