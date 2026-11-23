// rtl/common/sync2.sv -- two-flop synchronizer.
//
// Use only for a single bit, or for a bus on which at most one bit changes at a time (gray code).
// A binary bus must not go through this cell: bits can arrive in different cycles.
//
// The flops are named data_sync_q1 / data_sync_q2. The SDC (set_max_delay -datapath_only to
// *_sync_q1*), LEC and gate-level simulation (timing checks off on the first stage) find
// synchronizers by that name, so do not rename them.
//
// Reset: asynchronous, to 0 (D-002: the library has async-clear flops only). A signal whose
// idle value is 1 must be inverted before and after this cell if it needs a reset value.

module sync2 #(
  parameter int WIDTH = 1
) (
  input  logic             clk,
  input  logic             rst_n,  // asynchronous, active low
  input  logic [WIDTH-1:0] d,      // from another clock domain, or from a pad
  output logic [WIDTH-1:0] q       // synchronized to clk, two cycles later
);

  logic [WIDTH-1:0] data_sync_q1, data_sync_q2;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      data_sync_q1 <= '0;
      data_sync_q2 <= '0;
    end else begin
      data_sync_q1 <= d;
      data_sync_q2 <= data_sync_q1;
    end
  end

  assign q = data_sync_q2;

endmodule
