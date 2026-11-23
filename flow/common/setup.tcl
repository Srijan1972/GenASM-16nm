if {![info exists ::env(GENASM_ROOT)]} {
    error "GENASM_ROOT is not set: source env/setup.sh first"
}
uplevel #0 [list source [file join $::env(GENASM_ROOT) env pdk.tcl]]
uplevel #0 [list source [file join $::env(GENASM_ROOT) flow common procs.tcl]]
uplevel #0 [list source [file join $::env(GENASM_ROOT) flow common tech.tcl]]
uplevel #0 [list source [file join $::env(GENASM_ROOT) flow common design_config.tcl]]
