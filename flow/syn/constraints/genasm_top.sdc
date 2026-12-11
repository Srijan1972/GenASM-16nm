# flow/syn/constraints/genasm_top.sdc -- M1 GenASM chip (genasm_top): constraints shared by both modes.
#
# Read together with one mode file (the MMMC constraint modes, as for pc_top):
#   create_constraint_mode -name func   -sdc_files {genasm_top.sdc genasm_top_func.sdc}    PLL clock
#   create_constraint_mode -name bypass -sdc_files {genasm_top.sdc genasm_top_bypass.sdc}  ref_clk
# The mode files contain only the set_case_analysis on the clock mux.
#
# Starts from pc_top.sdc (S1-7) and adds the stream clock, the two async FIFOs and the stream
# I/O. Clocks, domains and crossings: docs/spec/spec.md section 6; stream timing section 2.2.
# Load and slew values from TSMC Lab/Design/top/sdc/N16_ADFP.sdc. Owner: Srijan, reviewed by Haseeb.

# ---------------------------------------------------------------- clocks
# ref_clk: 25 MHz pad clock, PLL reference and (bypass mode) core clock.
create_clock -name ref_clk    -period 40.0 [get_ports ref_clk]
# clk_pll: 1 GHz, defined on the PLL output pin as TSMC's N16_ADFP.sdc does (PLL_FOUT:period 1).
create_clock -name clk_pll    -period 1.0  [get_pins u_clk_rst_gen/u_pll/FOUT]
# spi_sclk: SPI clock, at most 25 MHz (spec section 3). Toggles only during transactions.
create_clock -name spi_sclk   -period 40.0 [get_ports spi_sclk]
# clk_stream: both streams, at most 100 MHz (spec section 2.2). Free-running from the host.
create_clock -name clk_stream -period 10.0 [get_ports stream_clk]

set_clock_uncertainty -setup 0.05 [get_clocks clk_pll]
set_clock_uncertainty -hold  0.02 [get_clocks clk_pll]
set_clock_uncertainty -setup 0.20 [get_clocks {ref_clk spi_sclk clk_stream}]
set_clock_uncertainty -hold  0.05 [get_clocks {ref_clk spi_sclk clk_stream}]

# The four clocks are asynchronous to each other. -allow_paths keeps the crossing paths visible
# to timing analysis: without it set_clock_groups turns them into false paths, and a false path
# overrides set_max_delay (Genus/Innovus/Tempus command references), so the crossing limits below
# would be silently ignored. Consequence: every intended crossing needs a set_max_delay below, and
# any other path between these clocks shows up as a violation. That is deliberate: it is an
# unintended clock-domain crossing.
set_clock_groups -name async_clocks -asynchronous -allow_paths \
    -group [get_clocks clk_pll] \
    -group [get_clocks spi_sclk] \
    -group [get_clocks ref_clk] \
    -group [get_clocks clk_stream]

# ---------------------------------------------------------------- clock-domain crossings
# -ignore_clock_latency is the SDC 2.1 form of "datapath only": clock latencies are not counted.
#
# 1. Synchronizer first stages: sync2 (data_sync_q1) and reset_sync (rst_sync_q1). Covers the SPI
#    request toggle (sclk -> clk_core), the acknowledge toggle (clk_core -> sclk) and the gray
#    pointers of both stream FIFOs (clk_stream <-> clk_core). One destination cycle at 1 GHz;
#    keeps gray-bus skew under a cycle of the faster clock.
set_max_delay 1.0 -ignore_clock_latency -to [get_cells -hierarchical *_sync_q1_reg*]

# 2. SPI command holding registers (sclk domain, written at the 44th sclk edge) -> core capture
#    registers (clk_core, loaded when the synchronized request arrives two to three cycles later).
set_max_delay 1.0 -ignore_clock_latency \
    -from [get_cells -hierarchical hold_*_reg*] \
    -to   [get_cells -hierarchical cap_*_reg*]

# 3. SPI response register (clk_core) -> spi_miso, combinational through the bit-select mux.
#    Written at least 16 core cycles before the next transaction reads it (spec section 3).
set_max_delay 10.0 -ignore_clock_latency \
    -from [get_cells -hierarchical resp_hold_reg*] \
    -to   [get_ports spi_miso]

# 4. Async FIFO storage read (rtl/common/async_fifo.sv). Each FIFO's fifo_mem is written on one
#    clock and read on the other, through the read pointer's mux, only after the entry's write
#    pointer has crossed through the two synchronizer stages, so the entry is stable for at least
#    two read-clock cycles when it is sampled. Bound it to one period of the reading clock:
#      stream_rx: fifo_mem (clk_stream) -> parser registers (clk_core: clk_pll, ref_clk in bypass)
#      stream_tx: fifo_mem (clk_core)   -> so_data_q (clk_stream)
#    fifo_mem has no other fanout except its own hold mux (a same-clock path), which these limits
#    cover harmlessly.
set_max_delay 1.0 -ignore_clock_latency \
    -from [get_cells -hierarchical fifo_mem_reg*] \
    -to   [get_clocks {clk_pll ref_clk}]
set_max_delay 10.0 -ignore_clock_latency \
    -from [get_cells -hierarchical fifo_mem_reg*] \
    -to   [get_clocks clk_stream]

# 5. No hold check on the crossings above (decision D-011). -allow_paths keeps these paths
#    timed, so without this the tools check hold against whichever edge of the other clock comes
#    nearest, a relation that does not exist between asynchronous clocks, and hold fixing then
#    pads the crossings with delay cells for nothing. Setup stays bounded by the limits above.
#    Only paths that already have a set_max_delay are listed here; any other path between the
#    clocks is still checked for setup and hold, so an unintended crossing still shows up.
set_false_path -hold -to [get_cells -hierarchical *_sync_q1_reg*]
set_false_path -hold \
    -from [get_cells -hierarchical hold_*_reg*] \
    -to   [get_cells -hierarchical cap_*_reg*]
set_false_path -hold \
    -from [get_cells -hierarchical resp_hold_reg*] \
    -to   [get_ports spi_miso]
set_false_path -hold \
    -from [get_cells -hierarchical fifo_mem_reg*] \
    -to   [get_clocks {clk_pll ref_clk clk_stream}]

# ---------------------------------------------------------------- static and monitor pins
# Straps and reset: change only while the chip is idle. rst_n resets the SPI logic directly and
# the core and stream domains through reset_sync (whose first stages are covered above).
set_false_path -from [get_ports {rst_n pll_bypass pll_pd}]
# PLL lock: asynchronous status. Goes to the pll_lock pad, the STATUS synchronizer and the core
# and stream reset requests; all of them tolerate any arrival time. The PLL .lib has a zero-delay
# arc FIN -> LD, through which ref_clk would propagate as a clock into those data and reset pins
# (Genus check_timing_intent: "sequential data pins driven by a clock signal"). Cut it.
set_disable_timing -from FIN -to LD [get_cells u_clk_rst_gen/u_pll]
# Monitor outputs, observed asynchronously by the tester (pll_lock, heartbeat frequency).
set_false_path -to [get_ports {pll_lock heartbeat}]

# ---------------------------------------------------------------- SPI I/O (mode 0)
# The host launches mosi and cs_n after the falling sclk edge and samples miso at the rising
# edge. Delays as in TSMC's N16_ADFP.sdc: max 10 %, min 1 % of the period.
set_input_delay  -clock spi_sclk -clock_fall -max 4.0 [get_ports {spi_mosi spi_cs_n}]
set_input_delay  -clock spi_sclk -clock_fall -min 0.4 [get_ports {spi_mosi spi_cs_n}]
set_output_delay -clock spi_sclk -max 4.0 [get_ports spi_miso]
set_output_delay -clock spi_sclk -min 0.4 [get_ports spi_miso]

# ---------------------------------------------------------------- stream I/O (spec section 2.2)
# Both streams are synchronous to stream_clk at the pins: the host launches si_data, si_valid
# and so_ready from the rising edge and samples si_ready, so_data and so_valid at the next rising
# edge. Host timing budget (spec 2.2): output valid 0.5 to 3.0 ns after its edge, setup 3.0 ns,
# hold 0.5 ns.
set_input_delay  -clock clk_stream -max 3.0 [get_ports {si_data* si_valid so_ready}]
set_input_delay  -clock clk_stream -min 0.5 [get_ports {si_data* si_valid so_ready}]
set_output_delay -clock clk_stream -max 3.0 [get_ports {so_data* so_valid si_ready}]
set_output_delay -clock clk_stream -min -0.5 [get_ports {so_data* so_valid si_ready}]

# ---------------------------------------------------------------- environment
set_input_transition 0.2 [all_inputs]
set_load 2.0 [all_outputs]
