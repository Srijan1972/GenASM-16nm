proc pnr_step_route {} {
    global PDK TECH CFG

    set_db route_design_with_timing_driven true
    set_db route_design_with_si_driven true
    set diodes [gf_cells $TECH(antenna_cells) 0]
    if {[llength $diodes]} {
        gf_soft {set_db route_design_antenna_diode_insertion true}
        gf_soft [list set_db route_design_antenna_cell_name $diodes]
    } else {
        gf_warn "no antenna diode cell matches TECH(antenna_cells): antenna repair is by layer hopping only"
    }

    route_design

    set_db extract_rc_engine post_route
    gf_soft [list set_db extract_rc_effort_level [gf_env PNR_RC_EFFORT medium]]
    set_db delaycal_enable_si true

    opt_design -post_route -setup -hold

    set short {}
    foreach view [lindex [gf_views pnr] 1] {
        lassign [gf_wns hold $view] slack why
        if {$slack ne "NA" && ($slack < 0.0 || [string index [string trim $slack] 0] eq "-")} {
            lappend short "$view $slack"
        }
    }
    if {[llength $short]} {
        gf_note route_hold_pass2 "hold still negative after the first post-route optimization ([join $short {, }]): running opt_design -post_route -hold once more"
        opt_design -post_route -hold
    }

    pnr_time post_route reports/route
}
