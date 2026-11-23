if {![info exists ::env(GENASM_ROOT)]} {
    error "GENASM_ROOT is not set: source env/setup.sh first"
}
uplevel #0 [list source [file join $::env(GENASM_ROOT) flow common setup.tcl]]

proc genasm_build_mmmc {} {
    global PDK CFG

    set fmt     [gf_env MMMC_STDCELL_FMT lib]
    set viewset [gf_env MMMC_VIEWSET pnr]

    set done_lib {}
    set done_rc  {}
    foreach {view corner rc temp kind} $CFG(corners) {
        if {[lsearch -exact $done_lib $corner] < 0} {
            lappend done_lib $corner
            create_library_set -name ls_$corner -timing [pdk_corner_libs $corner $fmt]
            create_timing_condition -name tc_$corner -library_sets [list ls_$corner]
        }
        set rc_name [gf_rc_name $rc $temp]
        if {[lsearch -exact $done_rc $rc_name] < 0} {
            lappend done_rc $rc_name
            create_rc_corner -name $rc_name -qrc_tech $PDK(qrc_$rc) -temperature $temp
        }
        create_delay_corner -name dc_$view -timing_condition tc_$corner -rc_corner $rc_name
    }

    foreach mode $CFG(modes) {
        foreach f $CFG(sdc,$mode) {
            if {![file readable $f]} {
                gf_die "mmmc: SDC not readable: $f"
            }
        }
        create_constraint_mode -name $mode -sdc_files $CFG(sdc,$mode)
        foreach {view corner rc temp kind} $CFG(corners) {
            create_analysis_view -name ${mode}_$view -constraint_mode $mode -delay_corner dc_$view
        }
    }

    lassign [gf_views $viewset] setup hold
    set_analysis_view -setup $setup -hold $hold
}

genasm_build_mmmc
