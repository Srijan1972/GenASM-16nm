source [file join $::env(GENASM_ROOT) flow common setup.tcl]

proc sta_main {} {
    global PDK TECH CFG

    set top $CFG(top)
    file mkdir reports outputs

    set netlist $CFG(pnr_dir)/outputs/$top.v
    if {![file readable $netlist]} {
        gf_die "routed netlist not found: $netlist"
    }

    set_multi_cpu_usage -local_cpu $CFG(threads)
    set ::env(MMMC_STDCELL_FMT) ccs
    set ::env(MMMC_VIEWSET) sta
    read_mmmc [file join $CFG(root) flow common mmmc.tcl]
    gf_read_lefs $PDK(lef_list)
    read_netlist $netlist -top $top
    init_design

    foreach rc [gf_rc_corners {setup hold}] {
        set spef $CFG(rc_dir)/outputs/$top.$rc.spef.gz
        if {![file readable $spef]} {
            gf_die "SPEF not found: $spef (run make rc DESIGN=$CFG(design))"
        }
        read_spef -rc_corner $rc $spef
    }

    set_db timing_analysis_type ocv
    set_db timing_analysis_cppr both
    set_interactive_constraint_modes [all_constraint_modes -active]
    set_propagated_clock [all_clocks]
    set_interactive_constraint_modes {}

    update_timing -full

    gf_soft {check_timing -verbose > reports/check_timing.rpt}
    gf_soft {report_analysis_coverage > reports/analysis_coverage.rpt}
    gf_soft {report_constraint -all_violators > reports/all_violators.rpt}
    gf_soft {report_annotated_parasitics > reports/annotated_parasitics.rpt}
    gf_soft {report_clocks > reports/clocks.rpt}

    lassign [gf_views sta] setup_views hold_views
    foreach view $setup_views {
        gf_soft [list report_timing -late -view $view -max_paths 50 > reports/setup_$view.rpt]
    }
    foreach view $hold_views {
        gf_soft [list report_timing -early -view $view -max_paths 50 > reports/hold_$view.rpt]
    }
    gf_timing_gates sta $setup_views $hold_views

    set views [concat $setup_views $hold_views]
    gf_drv_gates sta reports/all_violators.rpt $views 1

    set text ""
    if {[file readable reports/check_timing.rpt]} {
        set fh [open reports/check_timing.rpt r]
        set text [read $fh]
        close $fh
    }
    lassign [gf_unconstrained_endpoints $text $views] summary records pins
    set unexpected {}
    array set used {}
    dict for {pin where} $pins {
        set ok 0
        foreach pat $CFG(unconstrained_ok) {
            if {[string match $pat $pin]} {
                set ok 1
                set used($pat) 1
                break
            }
        }
        if {!$ok} {
            lappend unexpected $pin
        }
    }
    set fh [open reports/unconstrained_unexpected.rpt w]
    foreach pin $unexpected {
        puts $fh "$pin [dict get $pins $pin]"
    }
    close $fh
    file delete -force reports/unconstrained_unexpected_paths.rpt
    foreach pin [lrange $unexpected 0 19] {
        set view [lindex [dict get $pins $pin] 0]
        set flag [expr {[lsearch -exact $hold_views $view] >= 0 ? "-early" : "-late"}]
        gf_soft [list report_timing $flag -unconstrained -to $pin -view $view -max_paths 1 >> reports/unconstrained_unexpected_paths.rpt]
    }
    foreach pat $CFG(unconstrained_ok) {
        if {![info exists used($pat)]} {
            gf_warn "CFG(unconstrained_ok) pattern $pat matches no unconstrained endpoint: remove it from design_config.tcl"
        }
    }
    if {$text eq ""} {
        gf_gate unconstrained_endpoints 0 "reports/check_timing.rpt is empty or missing"
    } elseif {![string match "*TIMING CHECK SUMMARY*" $text]} {
        gf_gate unconstrained_endpoints 0 "reports/check_timing.rpt has no summary table"
    } elseif {$records != $summary} {
        gf_gate unconstrained_endpoints 0 "check_timing counts $summary unconstrained endpoints, $records could be read from reports/check_timing.rpt"
    } else {
        gf_gate unconstrained_endpoints [expr {[llength $unexpected] == 0}] \
            "[llength $unexpected] unexpected of [dict size $pins] unconstrained endpoint pins ($records in all views); the rest are listed in CFG(unconstrained_ok) (reports/unconstrained_unexpected.rpt)"
    }

    foreach mode $CFG(modes) {
        foreach view {setup_ssm40 hold_ff125} {
            set file outputs/$top.${mode}_$view.sdf.gz
            file delete -force $file
            write_sdf -view ${mode}_$view $file
            gf_gate "sdf_${mode}_$view" [expr {[file exists $file] && [file size $file] > 0}] $file
        }
    }
}

set code 1
if {[catch {sta_main} err]} {
    puts "FLOW_ERROR: $err"
    puts $::errorInfo
} else {
    set code [gf_finish reports/summary.rpt]
}
exit $code
