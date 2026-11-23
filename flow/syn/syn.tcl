source [file join $::env(GENASM_ROOT) flow common setup.tcl]

proc syn_find_inst {path} {
    set insts [get_db insts *$path]
    if {[llength $insts] != 1} {
        set insts [get_db insts -if ".name == *$path"]
    }
    return $insts
}

proc syn_main {} {
    global PDK TECH CFG

    set top $CFG(top)
    file mkdir reports outputs

    set_db max_cpus_per_server $CFG(threads)
    set_db hdl_error_on_latch true
    set_db hdl_error_on_blackbox true
    set_db auto_ungroup none
    set_db remove_assigns true
    gf_soft {set_db use_tiehilo_for_const none}
    gf_soft {set_db use_scan_seqs_for_non_dft false}

    set ::env(MMMC_STDCELL_FMT) lib
    set ::env(MMMC_VIEWSET) pnr
    read_mmmc [file join $CFG(root) flow common mmmc.tcl]
    gf_read_lefs $PDK(lef_list)

    set fl [gf_filelist $CFG(filelist)]
    set hdl_opts [list -sv]
    if {[llength [dict get $fl defines]]} {
        lappend hdl_opts -define [dict get $fl defines]
    }
    if {[llength [dict get $fl incdirs]]} {
        set_db init_hdl_search_path [dict get $fl incdirs]
    }
    read_hdl {*}$hdl_opts [dict get $fl files]
    elaborate $top
    init_design

    check_design -unresolved > reports/check_design_unresolved.rpt
    gf_soft {check_design -all > reports/check_design.rpt}
    gf_soft {check_timing_intent -verbose > reports/check_timing_intent.rpt}

    set n_avoid [gf_dont_use $PDK(dont_use) true]
    if {$n_avoid == 0} {
        gf_die "TSMC's dont_use list matched no library cell: check PDK(dont_use) in env/pdk.tcl"
    }
    gf_note dont_use "$n_avoid library cells excluded by TSMC's dont_use list"

    foreach path $CFG(preserve_insts) {
        set insts [syn_find_inst $path]
        if {[llength $insts] != 1} {
            gf_die "preserve: expected one instance matching *$path, found [llength $insts]"
        }
        set_db $insts .preserve true
        gf_note preserve $path
    }

    set macros {}
    foreach cell $CFG(macro_cells) {
        gf_soft {lappend macros "$cell x[llength [get_db insts -if ".base_cell.name == $cell"]]"}
    }
    gf_note macros [join $macros ", "]

    set clock_cells {}
    gf_soft {set clock_cells [get_db insts -if {.base_cell.name == CK*}]}
    if {[llength $clock_cells]} {
        set_db $clock_cells .preserve true
        gf_note preserve_clock_cells "[llength $clock_cells] RTL-instantiated CK* cells: [get_db $clock_cells .name]"
    }

    syn_generic
    syn_map
    syn_opt

    write_hdl > outputs/$top.v
    lassign [gf_views pnr] setup_views hold_views
    foreach mode $CFG(modes) {
        set view [lindex [lsearch -all -inline $setup_views ${mode}_*] 0]
        gf_soft [list write_sdc -view $view > outputs/$top.$mode.sdc]
    }
    gf_soft {write_db outputs/$top.db}
    if {[catch {write_do_lec -golden_design rtl -revised_design [file normalize outputs/$top.v] \
                    -logfile [file normalize logs/rtl2syn.lec.log] > outputs/rtl2syn.do} err]} {
        gf_fail "write_do_lec failed: [lindex [split $err "\n"] 0]"
    }

    gf_soft {report_area > reports/area.rpt}
    gf_soft {report_gates > reports/gates.rpt}
    gf_soft {report_qor > reports/qor.rpt}
    gf_soft {report_power > reports/power.rpt}
    gf_soft {report_clocks > reports/clocks.rpt}
    gf_soft {report_timing -max_paths 20 > reports/timing_worst.rpt}
    gf_soft {check_timing_intent -verbose > reports/check_timing_intent_mapped.rpt}
    gf_soft {check_design -all > reports/check_design_mapped.rpt}
    foreach view $setup_views {
        if {[catch {report_timing -max_paths 10 -view $view > reports/timing_$view.rpt}]} {
            gf_soft [list report_timing -max_paths 10 -views $view > reports/timing_$view.rpt]
        }
    }

    gf_gate netlist_written [expr {[file exists outputs/$top.v] && [file size outputs/$top.v] > 0}] "outputs/$top.v"

    foreach {name filter} {
        no_latches       {.is_latch == true}
        no_unresolved    {.unresolved == true}
    } {
        if {[catch {set objs [get_db insts -if $filter]} err]} {
            gf_warn "gate $name could not be evaluated ([lindex [split $err "\n"] 0]); check reports/check_design_mapped.rpt"
        } else {
            gf_gate $name [expr {[llength $objs] == 0}] "[llength $objs] instances"
        }
    }

    foreach path $CFG(preserve_insts) {
        set insts [syn_find_inst $path]
        gf_gate "kept_[file tail $path]" [expr {[llength $insts] == 1}] "$path present after mapping"
    }

    set slack ""
    gf_soft {set slack [get_db [get_db designs $top] .slack]}
    if {$slack eq "" || ![string is double -strict $slack]} {
        gf_warn "could not read the design slack; check reports/qor.rpt and reports/timing_*.rpt"
    } else {
        gf_gate setup_timing [expr {$slack >= 0}] "worst setup slack $slack ps over [llength $setup_views] views"
    }
}

set code 1
if {[catch {syn_main} err]} {
    puts "FLOW_ERROR: $err"
    puts $::errorInfo
} else {
    set code [gf_finish reports/summary.rpt]
}
exit $code
