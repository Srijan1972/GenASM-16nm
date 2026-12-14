// verif/common/dc_sram_check.sv -- bound into every dc_sram: no bank is read and written in the
// same cycle (spec section 8.2).
//
// Why a check of its own. A read and a write of the same row at the same edge return X (spec 8.2,
// rtl/mem/sram_2p_128x64.sv), and nothing else in the sign-off would show it:
//   * static timing cannot: the library's read/write check between CLKR and CLKW depends on the
//     addresses (docs/flow_notes.md section 4, "Unconstrained endpoints");
//   * the TSMC model only prints a line, which verif/run_sim.sh does not look for, and an X that
//     no result depends on (D-012) passes every comparison.
//
// What is checked is the design rule, which is stricter than the macro's: the same bank, at any
// row, because a collision of rows is rare in a random test and one of banks is not. The runner
// keeps the rule by construction: it reads only the slot that is full and the loader writes only
// the slot that is free, and each slot has its own banks. An SPI read of the DC-SRAM (spec 3.2)
// keeps it only if the host reads while STATUS.idle = 1, or reads the slot that is not loading.
//
// The bind needs no change to the RTL. List this file in files.f after the RTL and
// genasm_tb_pkg.sv. It is empty in gate-level simulation (+define+GLS): the netlist does not keep
// the names.

`ifndef GLS

module dc_sram_check
  import genasm_pkg::*;
(
  input logic                clk,
  input logic                rst_n,
  // the macros' inputs, as sampled at the next rising edge
  input logic [DC_BANKS-1:0] we_q,
  input logic [DC_BANKS-1:0] re_q,
  input logic [SRAM_AW-1:0]  waddr_q,
  input logic [SRAM_AW-1:0]  raddr_q
);
  timeunit 1ns;
  timeprecision 1ps;

  longint unsigned n_write = 0, n_read = 0, n_both = 0, n_bad = 0;

  always @(posedge clk) begin
    if (rst_n === 1'b1) begin
      if (|we_q)            n_write++;
      if (|re_q)            n_read++;
      if (|we_q && |re_q)   n_both++;
      // !== also catches an X on an enable, which would corrupt the bank
      if ((we_q & re_q) !== '0) begin
        n_bad++;
        genasm_tb_pkg::tb_error($sformatf("%m: bank read and written in the same cycle: we %b row %0d, re %b row %0d%s",
                                          we_q, waddr_q, re_q, raddr_q,
                                          (waddr_q === raddr_q) ? " (same row: the read returns X)" : ""));
      end
    end
  end

  final $display("%m: %0d writes, %0d reads, %0d cycles with both, %0d in the same bank",
                 n_write, n_read, n_both, n_bad);

endmodule

bind dc_sram dc_sram_check u_check (
  .clk    (clk),
  .rst_n  (rst_n),
  .we_q   (we_q),
  .re_q   (re_q),
  .waddr_q(waddr_q),
  .raddr_q(raddr_q)
);

`endif
