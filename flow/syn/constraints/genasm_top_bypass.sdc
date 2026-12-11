# flow/syn/constraints/genasm_top_bypass.sdc -- genasm_top "bypass" mode: the core runs on ref_clk (25 MHz).
# Read after genasm_top.sdc. u_clk_mux: S = 1 selects I1 = ref_clk (rtl/top/clk_rst_gen.sv).
set_case_analysis 1 [get_pins u_clk_rst_gen/u_clk_mux/S]
