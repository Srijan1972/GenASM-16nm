source [file join $::env(GENASM_ROOT) flow common setup.tcl]

proc rc_main {} {
    global PDK TECH CFG

    set top $CFG(top)
    file mkdir reports outputs

    set_multi_cpu_usage -local_cpu $CFG(threads)
    read_db $CFG(pnr_dir)/dbs/export.db
    set_multi_cpu_usage -local_cpu $CFG(threads)

    lassign [gf_views all] setup_views hold_views
    set_analysis_view -setup $setup_views -hold $hold_views

    set effort [gf_env RC_EFFORT signoff]
    set_db extract_rc_engine post_route
    set_db extract_rc_effort_level $effort
    set_db extract_rc_coupled true
    source [file join $CFG(root) flow pnr pnr_procs.tcl]
    pnr_qrc_map
    gf_note effort "extract_rc_effort_level $effort"

    extract_rc

    foreach rc [gf_rc_corners] {
        set file outputs/$top.$rc.spef.gz
        file delete -force $file
        write_parasitics -rc_corner $rc -spef_file $file
        gf_gate "spef_$rc" [expr {[file exists $file] && [file size $file] > 0}] $file
    }
}

set code 1
if {[catch {rc_main} err]} {
    puts "FLOW_ERROR: $err"
    puts $::errorInfo
} else {
    set code [gf_finish reports/summary.rpt]
}
exit $code
