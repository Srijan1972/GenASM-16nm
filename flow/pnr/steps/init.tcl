proc pnr_step_init {} {
    global PDK TECH CFG

    set netlist $CFG(syn_dir)/outputs/$CFG(top).v
    if {![file readable $netlist]} {
        gf_die "synthesized netlist not found: $netlist (run make syn DESIGN=$CFG(design))"
    }

    set ::env(MMMC_STDCELL_FMT) [gf_env PNR_STDCELL_FMT ccs]
    set ::env(MMMC_VIEWSET) pnr
    set_db init_power_nets  $CFG(power_nets)
    set_db init_ground_nets $CFG(ground_nets)
    read_mmmc [file join $CFG(root) flow common mmmc.tcl]
    gf_read_lefs $PDK(lef_list)
    read_netlist $netlist -top $CFG(top)
    init_design

    pnr_settings
    pnr_connect_pg

    foreach m $CFG(macros) {
        lassign $m name cell x y orient
        set inst [get_db insts $name]
        if {[llength $inst] != 1} {
            gf_die "macro instance '$name' not found in the netlist (hierarchy flattened or renamed?)"
        }
        set actual [get_db $inst .base_cell.name]
        if {$actual ne $cell} {
            gf_die "macro instance $name is a $actual, design_config.tcl expects $cell"
        }
    }
    gf_note macros "[llength $CFG(macros)] macro instances found"
    gf_note instances "[llength [get_db insts]] instances after init"

    gf_soft {check_timing -verbose > reports/init/check_timing.rpt}
    pnr_time pre_place reports/init
}
