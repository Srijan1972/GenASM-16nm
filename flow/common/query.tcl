if {![info exists ::env(GENASM_ROOT)]} {
    puts stderr "query.tcl: GENASM_ROOT is not set"
    exit 2
}
if {[catch {source [file join $::env(GENASM_ROOT) flow common setup.tcl]} err]} {
    puts stderr "query.tcl: $err"
    exit 1
}
set key [lindex $argv 0]
switch -- $key {
    rc_corners {
        if {[lindex $argv 1] eq "sta"} {
            puts [gf_rc_corners {setup hold}]
        } elseif {[lindex $argv 1] eq "power"} {
            puts [gf_rc_corners typ]
        } else {
            puts [gf_rc_corners]
        }
    }
    views {
        lassign [gf_views [lindex $argv 1]] setup hold
        puts "$setup : $hold"
    }
    default {
        if {![info exists CFG($key)]} {
            puts stderr "query.tcl: no CFG($key)"
            exit 1
        }
        puts $CFG($key)
    }
}
