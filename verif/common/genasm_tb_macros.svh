// verif/common/genasm_tb_macros.svh -- check macros for every testbench.
//
//   `CHECK_EQ(got, expected);  compares with !==, so an X or Z in `got` is a mismatch
//   `CHECK_TRUE(condition);
//   `TB_WAVES                  place once in the top module; dumps waves when run with WAVES=1
//
// A failed check prints the file, line, expression and both values, and counts an error in
// genasm_tb_pkg. End the test with genasm_tb_pkg::tb_finish(), which prints the verdict line
// that verif/run_sim.sh looks for.

`ifndef GENASM_TB_MACROS_SVH
`define GENASM_TB_MACROS_SVH

`define CHECK_EQ(got, expected) \
  genasm_tb_pkg::check_eq($sformatf("%s:%0d  %s", `__FILE__, `__LINE__, `"got`"), 512'(got), 512'(expected))

`define CHECK_TRUE(condition) \
  genasm_tb_pkg::check_true($sformatf("%s:%0d  %s", `__FILE__, `__LINE__, `"condition`"), (condition))

`define TB_WAVES \
`ifdef WAVES \
  initial begin \
    $shm_open("waves.shm"); \
    $shm_probe("AS"); \
  end \
`endif

`endif
