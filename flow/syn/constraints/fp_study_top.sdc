# flow/syn/constraints/fp_study_top.sdc -- floorplan-study netlist rtl/pc/fp_study_top.sv (task S-9).
#
# For task H-9: synthesis and early placement/global routing of the M1/M2 macro arrangement. No
# timing closure is expected, so there is one mode (func: the core on the PLL) and no bypass.
# Clock and PLL handling as in pc_top.sdc (spec section 6.1). No pads, so the two data ports get
# plain core-clock I/O delays. Owner: Srijan.

# ---------------------------------------------------------------- clocks
create_clock -name ref_clk -period 40.0 [get_ports ref_clk]
create_clock -name clk_pll -period 1.0  [get_pins u_clk_rst_gen/u_pll/FOUT]

set_clock_uncertainty -setup 0.05 [get_clocks clk_pll]
set_clock_uncertainty -hold  0.02 [get_clocks clk_pll]

# ref_clk only feeds the PLL here (the mux selects FOUT below); no path crosses.
set_clock_groups -name async_clocks -asynchronous \
    -group [get_clocks clk_pll] \
    -group [get_clocks ref_clk]

# u_clk_mux: S = 0 selects I0 = PLL FOUT (rtl/top/clk_rst_gen.sv).
set_case_analysis 0 [get_pins u_clk_rst_gen/u_clk_mux/S]

# ---------------------------------------------------------------- static and monitor pins
set_false_path -from [get_ports {rst_n pll_bypass pll_pd}]
set_disable_timing -from FIN -to LD [get_cells u_clk_rst_gen/u_pll]
set_false_path -to [get_ports pll_lock]
# reset_sync first stage: D is tied high, CDN comes from rst_n and pll_lock (both cut above).
set_max_delay 1.0 -ignore_clock_latency -to [get_cells -hierarchical *_sync_q1_reg*]
set_false_path -hold -to [get_cells -hierarchical *_sync_q1_reg*]

# ---------------------------------------------------------------- data ports
set_input_delay  -clock clk_pll 0.2 [get_ports si]
set_output_delay -clock clk_pll 0.2 [get_ports so*]

# ---------------------------------------------------------------- environment
set_input_transition 0.05 [all_inputs]
set_load 0.01 [all_outputs]
