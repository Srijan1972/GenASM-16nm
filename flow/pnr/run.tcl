source [file join $::env(GENASM_ROOT) flow common setup.tcl]
source [file join $::env(GENASM_ROOT) flow pnr pnr_procs.tcl]
source [file join $::env(GENASM_ROOT) flow pnr chip_procs.tcl]
foreach step {init floorplan power place cts route finish export} {
    source [file join $::env(GENASM_ROOT) flow pnr steps $step.tcl]
}

proc pnr_main {} {
    global CFG

    set steps [gf_env PNR_STEPS "init floorplan power place cts route finish export"]
    set prev  [gf_env PNR_PREV ""]
    file mkdir dbs reports outputs

    if {$prev ne ""} {
        gf_log "restoring dbs/$prev.db"
        read_db dbs/$prev.db
        pnr_settings
    }
    foreach step $steps {
        gf_step_begin $step
        file mkdir reports/$step
        if {[catch {pnr_step_$step} err]} {
            set info $::errorInfo
            if {[string trim $err] eq ""} {
                set err "a tool command failed without a message; the **ERROR lines above it in the log say why"
            }
            return -code error -errorinfo $info "step $step: $err"
        }
        write_db dbs/$step.db
        gf_step_end $step
    }
    return [lindex $steps end]
}

set code 1
if {[catch {pnr_main} result]} {
    puts "FLOW_ERROR: $result"
    puts $::errorInfo
} else {
    set code [gf_finish reports/summary_$result.rpt]
    file copy -force reports/summary_$result.rpt reports/summary.rpt
}
exit $code
