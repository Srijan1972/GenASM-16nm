# flow/syn/constraints/pc_top_func.sdc -- pc_top "func" mode: the core runs on the PLL (clk_pll).
# Read after pc_top.sdc. u_clk_mux: S = 0 selects I0 = PLL FOUT (rtl/top/clk_rst_gen.sv).
set_case_analysis 0 [get_pins u_clk_rst_gen/u_clk_mux/S]
