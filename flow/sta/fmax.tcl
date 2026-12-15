# flow/sta/fmax.tcl -- one Tempus run of the highest-frequency check (M3 task H3-1) at one clk_pll
# period. Called by flow/sta/run_fmax.sh once per period, in its own directory.
#
# Inputs (environment): FMAX_PERIOD (ns), SRC_RUNS (runs/$MS of the run to analyse; only read).
# It analyses the routed netlist and SPEF of $SRC_RUNS in func mode, the mode in which clk_pll
# clocks the core, with the clk_pll period set to FMAX_PERIOD. Every constraint of genasm_top.sdc
# that is one clk_pll period is scaled with it: the clock itself and the three set_max_delay 1.0
# limits of the clock-domain crossings (synchronizer first stages, SPI hold -> capture registers,
# async FIFO storage -> clk_pll). The 10 ns limits belong to the stream and SPI clocks and stay.
# Writes only into the current directory: reports/, outputs/slack.csv, reports/summary.rpt.

source [file join $::env(GENASM_ROOT) flow common setup.tcl]

# genasm_top.sdc with the clk_pll period and the clk_pll-derived limits set to $period.
proc fmax_scaled_sdc {src dst period} {
    set fh [open $src r]
    set text [read $fh]
    close $fh
    set n_clk [regsub -all -line {^(create_clock -name clk_pll +-period )1\.0( )} $text "\\1$period\\2" text]
    set n_max [regsub -all -line {^set_max_delay 1\.0 } $text "set_max_delay $period " text]
    if {$n_clk != 1 || $n_max != 3} {
        gf_die "fmax: expected 1 clk_pll clock and 3 set_max_delay 1.0 in $src, found $n_clk and $n_max: update fmax.tcl with the SDC"
    }
    set fh [open $dst w]
    puts $fh "# [file tail $src] with clk_pll at $period ns (flow/sta/fmax.tcl). Generated: do not edit."
    puts -nonewline $fh $text
    close $fh
    return [list $n_clk $n_max]
}

# The MMMC of mmmc.tcl, for one constraint mode (func) with the given SDC files.
proc fmax_write_mmmc {file sdcs} {
    global PDK CFG
    set fh [open $file w]
    set done_lib {}
    set done_rc {}
    set setup {}
    set hold {}
    foreach {view corner rc temp kind} $CFG(corners) {
        if {$kind ni {setup hold}} continue
        if {$corner ni $done_lib} {
            lappend done_lib $corner
            puts $fh [list create_library_set -name ls_$corner -timing [pdk_corner_libs $corner ccs]]
            puts $fh [list create_timing_condition -name tc_$corner -library_sets [list ls_$corner]]
        }
        set rc_name [gf_rc_name $rc $temp]
        if {$rc_name ni $done_rc} {
            lappend done_rc $rc_name
            puts $fh [list create_rc_corner -name $rc_name -qrc_tech $PDK(qrc_$rc) -temperature $temp]
        }
        puts $fh [list create_delay_corner -name dc_$view -timing_condition tc_$corner -rc_corner $rc_name]
        if {$kind eq "setup"} { lappend setup func_$view }
        if {$kind eq "hold"}  { lappend hold func_$view }
    }
    puts $fh [list create_constraint_mode -name func -sdc_files $sdcs]
    foreach {view corner rc temp kind} $CFG(corners) {
        if {$kind ni {setup hold}} continue
        puts $fh [list create_analysis_view -name func_$view -constraint_mode func -delay_corner dc_$view]
    }
    puts $fh [list set_analysis_view -setup $setup -hold $hold]
    close $fh
    return [list $setup $hold]
}

proc fmax_main {} {
    global PDK TECH CFG

    set top $CFG(top)
    set period [gf_env FMAX_PERIOD ""]
    set src [gf_env SRC_RUNS ""]
    if {$period eq "" || $src eq ""} {
        gf_die "fmax: FMAX_PERIOD and SRC_RUNS must be set (flow/sta/run_fmax.sh sets them)"
    }
    if {"func" ni $CFG(modes) || [llength $CFG(sdc,func)] < 1} {
        gf_die "fmax: design $CFG(design) has no func mode"
    }
    set pnr_dir $src/pnr/$CFG(design)
    set rc_dir  $src/rc/$CFG(design)
    file mkdir reports outputs

    set netlist $pnr_dir/outputs/$top.v
    if {![file readable $netlist]} {
        gf_die "routed netlist not found: $netlist"
    }

    set sdcs $CFG(sdc,func)
    set scaled outputs/[file rootname [file tail [lindex $sdcs 0]]]_fmax.sdc
    lassign [fmax_scaled_sdc [lindex $sdcs 0] $scaled $period] n_clk n_max
    gf_note sdc "clk_pll period and $n_max set_max_delay limits set to $period ns ($scaled)"
    lassign [fmax_write_mmmc outputs/mmmc_fmax.tcl [lreplace $sdcs 0 0 [file normalize $scaled]]] setup_views hold_views

    set_multi_cpu_usage -local_cpu $CFG(threads)
    read_mmmc outputs/mmmc_fmax.tcl
    gf_read_lefs $PDK(lef_list)
    read_netlist $netlist -top $top
    init_design

    foreach rc [gf_rc_corners {setup hold}] {
        set spef $rc_dir/outputs/$top.$rc.spef.gz
        if {![file readable $spef]} {
            gf_die "SPEF not found: $spef"
        }
        read_spef -rc_corner $rc $spef
    }

    # As flow/sta/sta.tcl.
    set_db timing_analysis_type ocv
    set_db timing_analysis_cppr both
    set_interactive_constraint_modes [all_constraint_modes -active]
    set_propagated_clock [all_clocks]
    set_interactive_constraint_modes {}

    update_timing -full

    gf_soft {report_clocks > reports/clocks.rpt}
    gf_soft {report_constraint -all_violators > reports/all_violators.rpt}
    gf_soft {report_constraint -check_type pulse_width -all_violators > reports/pulse_width.rpt}
    gf_soft {report_constraint -check_type clock_period -all_violators > reports/clock_period.rpt}

    set fh [open outputs/slack.csv w]
    puts $fh "period_ns,view,check,wns_ns"
    foreach {check views} [list setup $setup_views hold $hold_views] {
        foreach view $views {
            set flag [expr {$check eq "setup" ? "-late" : "-early"}]
            gf_soft [list report_timing $flag -view $view -max_paths 20 > reports/${check}_$view.rpt]
            lassign [gf_wns $check $view] slack why
            puts $fh "$period,$view,$check,$slack"
            gf_note "wns_${check}_$view" "$slack ns at $period ns"
        }
    }
    close $fh
}

set code 1
if {[catch {fmax_main} err]} {
    puts "FLOW_ERROR: $err"
    puts $::errorInfo
} else {
    set code [gf_finish reports/summary.rpt]
}
exit $code
