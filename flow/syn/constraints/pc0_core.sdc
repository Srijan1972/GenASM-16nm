create_clock -name clk -period 1.0 [get_ports clk]

set_clock_uncertainty -setup 0.05 [get_clocks clk]
set_clock_uncertainty -hold  0.02 [get_clocks clk]

set_input_delay  -clock clk 0.2 [get_ports en]
set_output_delay -clock clk 0.2 [get_ports sig]

set_false_path -from [get_ports rst_n]

set_input_transition 0.05 [all_inputs]
set_load 0.01 [all_outputs]
