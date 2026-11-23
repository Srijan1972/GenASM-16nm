// rtl/common/reset_sync.sv -- reset synchronizer: asynchronous assert, synchronous deassert.
//
// rst_n_out goes low as soon as rst_n_in goes low, and high on the second rising clk edge after
// rst_n_in goes high. clk must be running for the reset to deassert.
//
// Per D-002, drive only registers that reset to 0 from rst_n_out asynchronously. Registers that
// reset to other values (all-ones bitvectors, LFSR seeds) use rst_n_out as a synchronous reset.
//
// The flops are named rst_sync_q1 / rst_sync_q2 so that they match the synchronizer pattern
// *_sync_q1 used by the SDC, LEC and gate-level simulation.

module reset_sync (
  input  logic clk,
  input  logic rst_n_in,   // asynchronous, active low
  output logic rst_n_out   // to the clk domain
);

  logic rst_sync_q1, rst_sync_q2;

  always_ff @(posedge clk or negedge rst_n_in) begin
    if (!rst_n_in) begin
      rst_sync_q1 <= 1'b0;
      rst_sync_q2 <= 1'b0;
    end else begin
      rst_sync_q1 <= 1'b1;
      rst_sync_q2 <= rst_sync_q1;
    end
  end

  assign rst_n_out = rst_sync_q2;

endmodule
