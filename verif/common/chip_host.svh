// verif/common/chip_host.svh -- the host side that every chip harness shares: the reference
// clock, the reset and PLL straps, the power-up sequence (spec 6.2) and the SPI host (spec 3.0).
// The M0 chip (pc_top) and the M1 chip (genasm_top) have the same ten pins for these and the
// same SPI protocol, so pc_chip_harness.sv and genasm_chip_harness.sv both include this file
// inside their module, after `import genasm_tb_pkg::*;` and before the DUT instance. It declares
// the pins as module-level signals named like the chip's ports.
//
// SPI: the response to a command arrives during the next transaction, so the host remembers
// what the next response must be and checks it: the echoed op and address always, the data
// when it is known (the write data of a write, 0 for a no-op). Read data is returned to the test.

  // ---------------------------------------------------------------- SPI opcodes and timing
  localparam logic [1:0] OP_NOP   = 2'b00;
  localparam logic [1:0] OP_NOP1  = 2'b01;  // the other no-op code
  localparam logic [1:0] OP_READ  = 2'b10;
  localparam logic [1:0] OP_WRITE = 2'b11;

  localparam real REF_PERIOD  = 40.0;  // ns, 25 MHz
  localparam real PLL_PERIOD  = 1.0;   // ns, 1 GHz
  localparam real T_RESET     = 1200.0; // ns with rst_n = 0 and pll_pd = 1 (spec 6.2: >= 1 us)
  localparam real T_LOCK_MAX  = 300_000.0; // ns, more than the real model's 200 us

  // ---------------------------------------------------------------- chip pins
  logic ref_clk    = 1'b0;
  logic rst_n      = 1'b0;
  logic pll_bypass = 1'b0;
  logic pll_pd     = 1'b1;
  logic spi_sclk   = 1'b0;
  logic spi_cs_n   = 1'b1;
  logic spi_mosi   = 1'b0;
  wire  spi_miso;
  wire  pll_lock;
  wire  heartbeat;

  always #(REF_PERIOD / 2.0) ref_clk = ~ref_clk;

  // Core clock period in the current mode.
  function automatic real core_period();
    return pll_bypass ? REF_PERIOD : PLL_PERIOD;
  endfunction

  // ---------------------------------------------------------------- power-up and reset

  // Protocol state
  real         sclk_period = 40.0;   // ns; spec: <= 25 MHz
  real         t_gap       = 1000.0; // ns, 44th rising sclk edge -> next cs_n fall (spec: >= 16 core cycles)
  realtime     t_edge44    = 0;      // time of the 44th rising edge of the last complete command
  realtime     t_cs_ok     = 0;      // earliest time cs_n may fall again
  bit          check_rsp   = 1;      // check every response against the expectation below
  bit          exp_known;            // the next response is predictable
  logic [11:0] exp_hdr;              // its {op, addr}
  bit          exp_data_known;
  logic [31:0] exp_data;
  int unsigned n_xfers = 0;          // complete transactions sent (for the test's own counts)
  int unsigned n_commands;           // complete commands since rst_n fell (request-toggle parity)

  // Expectation after a reset of the core: "no response", all zeros (spec 3.0).
  function automatic void expect_reset_response();
    exp_known      = 1;
    exp_hdr        = '0;
    exp_data_known = 1;
    exp_data       = '0;
  endfunction

  // Asserts reset with the given strap and holds it for T_RESET with the PLL powered down.
  task automatic assert_reset(input bit bypass);
    rst_n    = 1'b0;
    pll_pd   = 1'b1;
    spi_cs_n = 1'b1;
    spi_sclk = 1'b0;
    spi_mosi = 1'b0;
    #1.0;                   // the strap changes only while rst_n is low (spec 2.1)
    pll_bypass = bypass;
    n_commands = 0;
    expect_reset_response();
    #(T_RESET);
  endtask

  // Waits for the pll_lock pad; fails the test if it does not rise.
  task automatic wait_lock();
    fork
      begin
        fork
          wait (pll_lock === 1'b1);
          begin
            #(T_LOCK_MAX);
            tb_error("pll_lock did not rise (is PseudoMode=1 set? see pc_chip_harness.sv)");
          end
        join_any
        disable fork;
      end
    join
  endtask

  // Releases reset. In PLL mode starts the PLL and waits for lock. Returns when the core is
  // out of reset and the SPI may be used (spec 6.2 power-up sequence).
  task automatic release_reset();
    #0.013;                 // away from the reference clock edges
    rst_n = 1'b1;
    if (!pll_bypass) begin
      pll_pd = 1'b0;
      wait_lock();
    end
    #(4.0 * core_period() + sclk_period);
    t_cs_ok = $realtime;
  endtask

  task automatic power_up(input bit bypass);
    assert_reset(bypass);
    release_reset();
  endtask

  // ---------------------------------------------------------------- SPI host

  // miso must be 0 whenever the chip is not selected (spec 2.1).
  always @(spi_miso or spi_cs_n) begin
    if (spi_cs_n === 1'b1 && $realtime > 10.0) begin
      #5.0;                 // pad and gate delays
      if (spi_cs_n === 1'b1) `CHECK_EQ(spi_miso, 1'b0);
    end
  end

  // One transaction, bit level. Sends the first `nbits` bits of cmd (44 = a complete command;
  // fewer = cs_n rises early, the chip must discard it) followed by `extra` more sclk cycles
  // (the chip must ignore them and drive miso = 0). rsp = miso sampled before each of the
  // first 44 rising edges, as a host does. Does not check or update the expectation.
  task automatic spi_xfer_raw(input logic [43:0] cmd, output logic [43:0] rsp,
                              input int nbits = 44, input int extra = 0);
    real half;
    int  total;
    half  = sclk_period / 2.0;
    total = nbits + (nbits == 44 ? extra : 0);
    rsp   = 'x;

    if ($realtime < t_cs_ok) #(t_cs_ok - $realtime);
    spi_mosi = cmd[43];
    spi_cs_n = 1'b0;                    // sclk is low
    #(half);
    for (int b = 0; b < total; b++) begin
      if (b < 44) rsp[43 - b] = spi_miso;
      else        `CHECK_EQ(spi_miso, 1'b0);
      spi_sclk = 1'b1;                  // the chip samples mosi
      if (b == 43) t_edge44 = $realtime;
      #(half);
      spi_sclk = 1'b0;                  // the chip moves miso to the next bit
      spi_mosi = (b + 1 < 44) ? cmd[42 - b] : 1'($urandom_range(1));
      if (b + 1 < total) #(half);
    end
    #(half / 2.0);
    spi_cs_n = 1'b1;
    spi_mosi = 1'b0;
    if (nbits == 44) begin
      n_xfers++;
      n_commands++;
      t_cs_ok = t_edge44 + t_gap;
    end
    if (t_cs_ok < $realtime + half) t_cs_ok = $realtime + half;
  endtask

  // One complete command. Checks the response (to the previous command) against the
  // expectation, sets the expectation for the next one, and returns the response data.
  task automatic spi_cmd(input logic [1:0] op, input logic [9:0] addr, input logic [31:0] data,
                         output logic [31:0] rsp_data, input int extra = 0);
    logic [43:0] rsp;
    spi_xfer_raw({op, addr, data}, rsp, 44, extra);
    `CHECK_TRUE(!$isunknown(rsp));
    if (check_rsp && exp_known) begin
      `CHECK_EQ(rsp[43:32], exp_hdr);
      if (exp_data_known) `CHECK_EQ(rsp[31:0], exp_data);
    end
    rsp_data       = rsp[31:0];
    exp_known      = 1;
    exp_hdr        = {op, addr};
    exp_data_known = (op != OP_READ);
    exp_data       = (op == OP_WRITE) ? data : '0;
  endtask

  task automatic spi_write(input logic [9:0] addr, input logic [31:0] data);
    logic [31:0] unused;
    spi_cmd(OP_WRITE, addr, data, unused);
  endtask

  task automatic spi_nop();
    logic [31:0] unused;
    spi_cmd(OP_NOP, '0, '0, unused);
  endtask

  // Read: the read command, then a no-op whose response carries the data (spec 3.0 "Host
  // procedures"). Tests that read many addresses in a row use spi_cmd directly instead: each
  // read command returns the previous read's data.
  task automatic spi_read(input logic [9:0] addr, output logic [31:0] data);
    logic [31:0] unused;
    spi_cmd(OP_READ, addr, '0, unused);
    spi_cmd(OP_NOP, '0, '0, data);
  endtask

  // Read and compare.
  task automatic spi_expect(input logic [9:0] addr, input logic [31:0] expected,
                            input string what = "");
    logic [31:0] data;
    spi_read(addr, data);
    genasm_tb_pkg::check_eq($sformatf("read of address %0h %s", addr, what), 512'(data), 512'(expected));
  endtask
