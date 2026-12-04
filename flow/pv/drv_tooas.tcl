if {[catch {
    set files [lsort [glob -nocomplain -directory $::env(PV_FILL_DIR) *EOL*.gds]]
    if {[llength $files] == 0} {
        error "the fill deck wrote no *EOL*.gds in $::env(PV_FILL_DIR)"
    }
    set inputGds [lindex $files 0]
    set top [layout create $inputGds -dt_expand -preservePaths -preserveTextAttributes -preserveProperties]
    set TopCell [$top topcell]
    if {$TopCell eq ""} {
        puts "PV_INFO: [file tail $inputGds] has no cells"
        $top oasisout $::env(PV_OUT)
    } else {
        puts "PV_INFO: [file tail $inputGds] top cell $TopCell"
        $top oasisout $::env(PV_OUT) $TopCell
    }
} err]} {
    puts "PV_ERROR: $err"
    exit 1
}
puts "PV_OK"
exit 0
