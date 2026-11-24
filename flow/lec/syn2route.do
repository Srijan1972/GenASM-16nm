tclmode

# flow/lec/syn2route.do -- Conformal dofile: synthesized netlist (golden) vs. routed netlist
# (revised). Run by flow/lec/run.sh, which sets LEC_GOLDEN, LEC_REVISED and LEC_LOG; the
# design and the libraries come from flow/common (DESIGN and MS in the environment).
#
# Both sides are gate-level netlists of the same library cells. Standard cells are read from
# Liberty; SRAM, PLL and pads have no function in their .lib and become black boxes whose
# pins are compared. A cell that is in neither library is an error, not a black box.
# Place and route may resize, buffer and clone cells and builds the clock tree; none of that
# changes a compare point (flop, black-box pin or primary output).

set_dofile_abort exit
set_log_file $env(LEC_LOG) -replace
usage -auto -elapse

source [file join $env(GENASM_ROOT) flow common setup.tcl]
set top $CFG(top)

# One corner is enough: the function of a cell is the same in every corner's library.
set corner [lindex $CFG(corners) 1]
read_library -liberty -both [pdk_corner_libs $corner]

set_undefined_cell error -both
foreach cell $CFG(macro_cells) {
    add_notranslate_modules -library -both $cell
}

read_design -verilog -golden -lastmod -noelab $env(LEC_GOLDEN)
elaborate_design -golden -root $top
read_design -verilog -revised -lastmod -noelab $env(LEC_REVISED)
elaborate_design -revised -root $top

report_design_data
report_black_box

set_flatten_model -seq_constant
set_flatten_model -gated_clock
set_mapping_method -name first
set_analyze_option -auto

set_system_mode lec
report_unmapped_points -summary
report_unmapped_points -notmapped
add_compared_points -all
compare

report_compare_data -class nonequivalent -class abort -class notcompared
report_verification -verbose
report_statistics

exit -f
